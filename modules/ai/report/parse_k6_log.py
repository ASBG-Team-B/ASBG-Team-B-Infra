"""Convert one stock scenario from the team's k6_results.log to report JSON."""

import argparse
import json
import re
import shlex
from decimal import Decimal
from pathlib import Path


METRICS = (
    ("sold_at_teardown", "k6 종료 시점 판매량", "장"),
    ("remaining_stock_at_teardown", "k6 종료 시점 잔여 재고", "장"),
    ("accepted_requests", "예매 접수", "건"),
    ("reservation_accept_errors", "예매 접수 오류", "건"),
    ("http_requests", "k6 HTTP 요청", "건"),
    ("http_failures", "k6 HTTP 실패", "건"),
    ("k6_dropped_iterations", "k6 미전송", "건"),
    ("http_request_p50_ms", "k6 HTTP 응답 중앙값", "ms"),
    ("http_request_p95_ms", "k6 HTTP 응답 p95", "ms"),
    ("accept_to_result_p50_s", "접수→결과 중앙값 (결과 확인 건)", "초"),
    ("accept_to_result_p95_s", "접수→결과 p95 (결과 확인 건)", "초"),
    ("no_result_within_15s", "15초 안에 결과 없음", "건"),
)
RESULT = re.compile(
    r"결과\(run_id=(?P<run_id>[^\s)]+)\): 재고 (?P<stock>\d+)장 중 (?P<sold>\d+|\?)장 판매, "
    r"남은 재고 (?P<remaining>\d+|\?) \(샤드 (?P<shards>\d+)개"
)
HEADER = re.compile(r"(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})[ \t]+(.+)")
MS_PER_UNIT = {"ns": "0.000001", "µs": "0.001", "μs": "0.001", "us": "0.001",
               "ms": "1", "s": "1000", "m": "60000", "h": "3600000"}
DURATION_PART = re.compile(r"(\d+(?:\.\d+)?)(ns|µs|μs|us|ms|s|m|h)")


def trend_ms(summary, metric, statistic):
    fields = dict(item.split("=", 1) for item in summary.get(metric, "").split() if "=" in item)
    duration = fields.get(statistic)
    if duration is None:
        return None
    parts = DURATION_PART.findall(duration)
    if not parts or "".join(value + unit for value, unit in parts) != duration:
        raise ValueError(f"{metric} {statistic}의 시간 단위를 확인하세요: {duration}")
    return sum(Decimal(value) * Decimal(MS_PER_UNIT[unit]) for value, unit in parts)


def read_values(body, result, poll):
    summary = dict(re.findall(r"^\s*([a-z_0-9]+)\.{2,}:\s*([^\r\n]+)", body, re.MULTILINE))

    def count(key):
        if key not in summary:
            return None
        return int(summary[key].split()[0])

    def latency(metric, statistic, divisor=1):
        value = trend_ms(summary, metric, statistic)
        return float(value / divisor) if value is not None else None

    if "reservations_accepted" not in summary or "http_req_duration" not in summary:
        raise ValueError(f"{result['run_id']}의 k6 요약이 불완전합니다.")
    failed = re.search(r"(\d+) out of \d+", summary.get("http_req_failed", ""))
    return {
        "sold_at_teardown": int(result["sold"]) if result["sold"] != "?" else None,
        "remaining_stock_at_teardown": int(result["remaining"]) if result["remaining"] != "?" else None,
        "accepted_requests": count("reservations_accepted"),
        "reservation_accept_errors": count("reservations_accept_errors"),
        "http_requests": count("http_reqs"),
        "http_failures": int(failed[1]) if failed else None,
        "k6_dropped_iterations": count("dropped_iterations"),
        "http_request_p50_ms": latency("http_req_duration", "med"),
        "http_request_p95_ms": latency("http_req_duration", "p(95)"),
        "accept_to_result_p50_s": latency("reservation_end_to_end_ms", "med", 1000) if poll else None,
        "accept_to_result_p95_s": latency("reservation_end_to_end_ms", "p(95)", 1000) if poll else None,
        "no_result_within_15s": count("reservations_still_pending") if poll else None,
    }


def build_report(log, stock, source_label):
    runs = []
    seen_ids = set()
    conditions = None
    for block in re.split(r"^===[ \t]+", log, flags=re.MULTILINE)[1:]:
        header, _, body = block.partition("\n")
        entry = HEADER.fullmatch(header.strip())
        if not entry:
            raise ValueError(f"잘못된 실행 헤더: {header}")
        timestamp, command = entry.groups()
        if command == "health":
            continue
        options = dict(token.split("=", 1) for token in shlex.split(command) if "=" in token)
        # Defaults are those of the team's stock-load-test.js.
        if int(options.get("STOCK", 100)) != stock:
            continue
        result = RESULT.search(body)
        if result is None:
            raise ValueError(f"{timestamp} UTC 회차에 k6 종료 요약이 없습니다.")
        run_id, shards = result["run_id"], int(result["shards"])
        if int(result["stock"]) != stock or shards != int(options.get("SHARDS", 1)):
            raise ValueError(f"{run_id}의 실행 옵션과 종료 요약의 재고 또는 샤드 수가 다릅니다.")
        if run_id in seen_ids:
            raise ValueError(f"중복된 실행 ID: {run_id}")
        seen_ids.add(run_id)
        poll = options.get("POLL", "true") == "true"
        current = {
            "초기 재고": f"{stock:,}장",
            "목표 유입": f"초당 예매 시나리오 {int(options.get('RATE', 200))}건",
            "부하 시간": options.get("DURATION", "30s"),
            "설정 VU": int(options.get("VUS", 200)),
            "결과 조회": "최대 15초 (POLL=true)" if poll else "접수만 수행 (POLL=false)",
        }
        if conditions is not None and current != conditions:
            raise ValueError(f"{run_id}의 부하 또는 조회 조건이 달라 한 리포트로 비교할 수 없습니다.")
        conditions = current
        runs.append({
            "run_id": run_id,
            "label": f"샤드 {shards}",
            "shards": shards,
            "logged_at_utc": timestamp.replace(" ", "T") + "Z",
            "values": read_values(body, result, poll),
        })
    if not runs:
        raise ValueError(f"재고 {stock:,}장 회차를 찾을 수 없습니다.")
    title = "샤드 비교" if len({run["shards"] for run in runs}) > 1 else "테스트"
    return {
        "source": f"{source_label} · {stock:,}장 {title}",
        "test_conditions": conditions,
        "metrics": [{"key": key, "label": label, "unit": unit} for key, label, unit in METRICS],
        "runs": runs,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--log", required=True, type=Path, help="k6_results.log 경로")
    parser.add_argument("--stock", required=True, type=int, help="선택할 초기 재고")
    parser.add_argument("--source-label", required=True, help="테스트 날짜와 출처")
    parser.add_argument("--output", required=True, type=Path, help="새 리포트 JSON 경로")
    args = parser.parse_args()
    if not args.source_label.strip():
        parser.error("--source-label에 테스트 출처를 입력하세요.")
    try:
        report = build_report(args.log.read_text(encoding="utf-8-sig"), args.stock, args.source_label.strip())
        content = json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False)
        with args.output.open("x", encoding="utf-8") as output:
            output.write(content + "\n")
    except (ValueError, OSError) as error:
        parser.error(str(error))
    print(f"{len(report['runs'])}개 회차 저장: {args.output}")


if __name__ == "__main__":
    main()
