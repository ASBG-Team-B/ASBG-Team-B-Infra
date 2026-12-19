import argparse
import json
import logging
import re
from collections import Counter
from pathlib import Path


logger = logging.getLogger(__name__)
REPORT_DIR = Path(__file__).resolve().parent
CHART_METRICS = (
    "http_request_p95_ms",
    "api_p95_ms",
    "stock_deduct_p95_ms",
    "confirmed_p95_ms",
    "accept_to_result_p95_s",
    "sold_out_p95_ms",
)


def require_text(record, key, location):
    value = record.get(key)
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{location}.{key}에 비어 있지 않은 문자열이 필요합니다.")
    return value


def require_records(report, key):
    records = report.get(key)
    if not isinstance(records, list) or not records or not all(
        isinstance(record, dict) for record in records
    ):
        raise ValueError(f"{key}에 하나 이상의 JSON 객체가 필요합니다.")
    return records


def load_report(path):
    report = json.loads(path.read_text(encoding="utf-8-sig"))
    if not isinstance(report, dict):
        raise ValueError("입력의 최상위 값은 JSON 객체여야 합니다.")

    require_text(report, "source", "입력")
    if not isinstance(report.get("test_conditions"), dict):
        raise ValueError("test_conditions에 JSON 객체가 필요합니다.")

    metric_keys = set()
    for index, metric in enumerate(require_records(report, "metrics")):
        location = f"metrics[{index}]"
        key = require_text(metric, "key", location)
        require_text(metric, "label", location)
        if key in metric_keys:
            raise ValueError(f"중복된 지표 키가 있습니다. {key}")
        if not isinstance(metric.get("unit", ""), str):
            raise ValueError(f"{location}.unit에는 문자열이 필요합니다.")
        metric_keys.add(key)

    run_ids = set()
    for index, run in enumerate(require_records(report, "runs")):
        location = f"runs[{index}]"
        run_id = require_text(run, "run_id", location)
        require_text(run, "label", location)
        if run_id in run_ids:
            raise ValueError(f"중복된 회차 ID가 있습니다. {run_id}")
        run_ids.add(run_id)

        values = run.get("values")
        if not isinstance(values, dict):
            raise ValueError(f"{location}.values에 JSON 객체가 필요합니다.")
        unknown_keys = values.keys() - metric_keys
        if unknown_keys:
            raise ValueError(f"{run_id}에 정의되지 않은 지표가 있습니다. {', '.join(sorted(unknown_keys))}")
        for key, value in values.items():
            if value is not None and not isinstance(value, (str, int, float, bool)):
                raise ValueError(f"{run_id}의 {key} 값은 문자열, 숫자, 불리언, null 중 하나여야 합니다.")

    return report


def table_cell(value):
    if value is None:
        return "미확인"
    return " ".join(str(value).splitlines()).replace("\\", "\\\\").replace("|", "\\|")


def display_run_labels(runs):
    labels = {run["run_id"]: " ".join(run["label"].split()) for run in runs}
    label_counts = Counter(labels.values())
    return {
        run_id: f"{label} ({run_id})" if label_counts[label] > 1 else label
        for run_id, label in labels.items()
    }


def render_comparison_table(report, run_labels):
    runs = report["runs"]
    rows = [
        ["지표"] + [table_cell(run_labels[run["run_id"]]) for run in runs],
        ["---"] + ["---:"] * len(runs),
    ]

    for metric in report["metrics"]:
        label = metric["label"]
        if metric.get("unit"):
            label = f"{label} ({metric['unit']})"
        values = [table_cell(run["values"].get(metric["key"])) for run in runs]
        rows.append([table_cell(label)] + values)

    return "\n".join("| " + " | ".join(row) + " |" for row in rows)


def render_metric_chart(report, run_labels):
    priority = {key: index for index, key in enumerate(CHART_METRICS)}
    metrics = sorted(report["metrics"], key=lambda metric: priority.get(metric["key"], len(priority)))

    for metric in metrics:
        values = [run["values"].get(metric["key"]) for run in report["runs"]]
        # Keep missing or nonnumeric values distinct from a measured zero.
        values = [value if type(value) in (int, float) and value >= 0 else None for value in values]
        maximum = max((value for value in values if value is not None), default=None)
        if maximum is None:
            continue

        title = metric["label"]
        if metric.get("unit"):
            title = f"{title} ({metric['unit']})"
        if len(values) == 1:
            return f"**{title}** · {values[0]:,}"

        labels = [run_labels[run["run_id"]] for run in report["runs"]]
        label_width = max(map(len, labels))
        bar_width = 18
        rows = []
        for label, value in zip(labels, values):
            if value is None:
                rows.append(f"{label:<{label_width}}  {'':<{bar_width}}  미확인")
                continue
            blocks = max(1, round(value / maximum * bar_width)) if value > 0 else 0
            bar = "█" * blocks
            rows.append(f"{label:<{label_width}}  {bar:<{bar_width}}  {value:,}")
        return f"**{title}**\n\n```text\n" + "\n".join(rows) + "\n```"

    return "차트로 표시할 실측값이 없습니다."


def whole_number_count(value):
    if type(value) is int:
        return value
    if isinstance(value, float) and value.is_integer():
        return int(value)
    return None


def result_confirmation_stats(values):
    accepted = whole_number_count(values.get("accepted_requests"))
    unconfirmed = whole_number_count(values.get("no_result_within_15s"))
    if accepted is None or unconfirmed is None or accepted <= 0:
        return None
    if not 0 <= unconfirmed <= accepted:
        return None
    return accepted, unconfirmed, unconfirmed / accepted


def lowest_runs(runs, values):
    if len(runs) < 2 or any(
        type(value) not in (int, float) or not value >= 0 for value in values
    ):
        return []

    lowest = min(values)
    return [run["run_id"] for run, value in zip(runs, values) if value == lowest]


def build_analysis_facts(report):
    runs = report["runs"]
    stats = [result_confirmation_stats(run["values"]) for run in runs]
    metric_labels = {metric["key"]: metric["label"] for metric in report["metrics"]}
    http_key = next(
        (key for key in ("http_request_p95_ms", "api_p95_ms") if key in metric_labels),
        None,
    )
    population = report["test_conditions"].get("결과 지연 집계 대상")
    if not population and "결과 확인 건" in metric_labels.get("accept_to_result_p95_s", ""):
        population = "상태 조회에서 결과를 확인한 예매"

    return {
        "http_response_p95_metric": http_key,
        "lowest_http_response_p95_runs": lowest_runs(
            runs, [run["values"].get(http_key) for run in runs]
        ),
        "lowest_15s_unconfirmed_rate_runs": lowest_runs(
            runs, [entry[2] if entry is not None else None for entry in stats]
        ),
        "result_latency_population": population,
        "confirmation_by_run": [
            {
                "run_id": run["run_id"],
                "label": run["label"],
                "accepted_requests": whole_number_count(run["values"].get("accepted_requests")),
                "unconfirmed_within_15s": entry[1] if entry is not None else None,
                "unconfirmed_rate_percent": round(entry[2] * 100, 2) if entry is not None else None,
            }
            for run, entry in zip(runs, stats)
        ],
    }


def build_model_input(report):
    return {**report, "analysis_facts": build_analysis_facts(report)}


def render_measured_conclusion(facts, run_labels):
    lines = []
    for criterion, key in (
        ("HTTP 응답 속도", "lowest_http_response_p95_runs"),
        ("15초 내 예매 결과 확인", "lowest_15s_unconfirmed_rate_runs"),
    ):
        run_ids = facts[key]
        if run_ids:
            labels = ", ".join(run_labels[run_id] for run_id in run_ids)
            lines.append(f"- **{criterion} 우선** · {labels}")
    return "\n".join(lines)


def render_measured_evidence(report, facts, run_labels):
    http_key = facts["http_response_p95_metric"]
    rows = [
        "| 회차 | HTTP 응답 p95 (ms) | 접수→결과 p95 (초) | 15초 내 결과 미확인 비율 (미확인 / 전체 접수) |",
        "| --- | ---: | ---: | ---: |",
    ]
    for run, confirmation in zip(report["runs"], facts["confirmation_by_run"]):
        values = run["values"]
        rate = confirmation["unconfirmed_rate_percent"]
        unconfirmed = "미확인"
        if rate is not None:
            count = confirmation["unconfirmed_within_15s"]
            accepted = confirmation["accepted_requests"]
            unconfirmed = f"{rate:.2f}% ({count:,}/{accepted:,}건)"

        rows.append(
            f"| {table_cell(run_labels[run['run_id']])} | {table_cell(values.get(http_key))} "
            f"| {table_cell(values.get('accept_to_result_p95_s'))} | {unconfirmed} |"
        )

    population = facts["result_latency_population"]
    if population:
        rows.extend(("", f"접수→결과 p95 집계 대상 · {population}"))
    return "\n".join(rows)


def render_interpretation(report, facts, model_topic=None):
    measurement_scope = []
    http_key = facts["http_response_p95_metric"]
    http_values = (run["values"].get(http_key) for run in report["runs"])
    if any(type(value) in (int, float) and value >= 0 for value in http_values):
        measurement_scope.append("HTTP 응답 p95는 개별 HTTP 요청의 응답 시간을 요약한다.")
    if any(row["unconfirmed_rate_percent"] is not None for row in facts["confirmation_by_run"]):
        measurement_scope.append(
            "15초 내 결과 미확인 비율은 전체 예매 접수 중 관측 시간 안에 결과를 확인하지 못한 비중이다."
        )

    default_topic = "measurement_scope"
    explanation = " ".join(measurement_scope)
    fastest_http = set(facts["lowest_http_response_p95_runs"])
    lowest_unconfirmed = set(facts["lowest_15s_unconfirmed_rate_runs"])
    if fastest_http and lowest_unconfirmed:
        if fastest_http.isdisjoint(lowest_unconfirmed):
            default_topic = "different_winners"
            explanation = (
                "HTTP 응답이 가장 빠른 회차와 예매 결과 미확인 비율이 가장 낮은 회차가 달랐다. "
                "응답 속도와 결과 확인 중 어느 지표를 우선하는지에 따라 유리한 구성이 달라진다."
            )
        else:
            default_topic = "shared_winner"
            explanation = (
                "두 지표에서 모두 최저값을 기록한 회차가 있다. "
                "이 판단은 이번 실험 조건에서 관측한 결과에 해당한다."
            )

    if model_topic is not None and model_topic != default_topic:
        logger.warning("Bedrock 해석 주제가 실측 결과와 다릅니다. 실측값으로 선택한 해석을 사용합니다.")
    return explanation


def render_unconfirmed_rate_chart(report, run_labels):
    rows = []
    has_valid_rate = False

    for run in report["runs"]:
        label = run_labels[run["run_id"]]
        stats = result_confirmation_stats(run["values"])
        if stats is None:
            rows.append(f"{label}  미확인")
            continue

        has_valid_rate = True
        accepted, unconfirmed, rate = stats
        bar_width = 20
        filled = round(rate * bar_width)
        bar = "█" * filled + "░" * (bar_width - filled)
        rows.append(f"{label}  {bar}  {rate:.2%} ({unconfirmed:,}/{accepted:,}건)")

    if not has_valid_rate:
        return None

    return "\n".join([
        "**15초 내 결과 미확인 비율 (%)**",
        "",
        "```text",
        *rows,
        "```",
        "",
        "막대 전체 폭은 100%이며, 비율은 전체 예매 접수 건을 기준으로 계산했다. "
        "15초 내 결과 미확인 건의 최종 처리 상태는 이 집계에서 확인할 수 없다.",
    ])


def render_test_conditions(report):
    return "\n".join(
        f"- {label} — {value if value is not None else '미확인'}"
        for label, value in report["test_conditions"].items()
    )


def render_limitations(report, facts):
    conditions = report["test_conditions"]
    labels = {
        "실행 횟수": "반복 측정",
        "목표 유입": "목표 유입량",
        "부하 시간": "부하 시간",
        "k6 동시 실행 사용자": "k6 동시 실행 설정",
        "결과 조회": "결과 조회 조건",
        "오토스케일링": "오토스케일링 설정",
        "Redis": "Redis 설정",
    }
    lines = [
        f"- **{label}** · {conditions[key]}"
        for key, label in labels.items()
        if conditions.get(key) not in (None, "")
    ]
    population = facts["result_latency_population"]
    if population:
        lines.append(f"- **접수→결과 지연 집계 대상** · {population}")
    return "\n".join(lines)


def render_presentation(report, analysis=None):
    sections = [f"# {report['source']}"]
    facts = build_analysis_facts(report)
    run_labels = display_run_labels(report["runs"])
    conclusion = render_measured_conclusion(facts, run_labels)
    if conclusion:
        sections.extend(("## 핵심 결론", conclusion))

    sections.extend((
        "## 수치 근거", render_measured_evidence(report, facts, run_labels),
        "## 실측 차트", render_metric_chart(report, run_labels),
    ))
    unconfirmed_rate_chart = render_unconfirmed_rate_chart(report, run_labels)
    if unconfirmed_rate_chart is not None:
        sections.append(unconfirmed_rate_chart)
    interpretation = render_interpretation(
        report, facts, (analysis or {}).get("interpretation_topic")
    )
    if interpretation:
        sections.extend(("## 해석", interpretation))
    limitations = render_limitations(report, facts)
    if limitations:
        sections.extend(("## 실험의 한계", limitations))

    sections.extend((
        "## 실험 조건",
        render_test_conditions(report),
        "## 전체 지표",
        render_comparison_table(report, run_labels),
    ))
    return "\n\n".join(sections)


def read_interpretation_topic(text):
    blocks = re.findall(
        r"^```(?:json)?[ \t]*\r?\n(.*?)^```[ \t]*\r?$",
        text,
        flags=re.IGNORECASE | re.MULTILINE | re.DOTALL,
    )
    candidate = blocks[0] if len(blocks) == 1 else text
    try:
        response = json.loads(candidate)
    except json.JSONDecodeError:
        return None

    if not isinstance(response, dict):
        return None
    topic = response.get("interpretation_topic")
    return topic.strip() if isinstance(topic, str) else None


def generate_analysis(client, model_id, prompt, input_json):
    response = client.converse(
        modelId=model_id,
        system=[{"text": prompt}],
        messages=[{"role": "user", "content": [{"text": input_json}]}],
        inferenceConfig={"maxTokens": 2000},
    )

    stop_reason = response.get("stopReason")
    if stop_reason != "end_turn":
        logger.warning("Bedrock 응답이 일반 종료로 끝나지 않았습니다. 종료 사유는 %s입니다.", stop_reason)

    content = response.get("output", {}).get("message", {}).get("content", [])
    analysis = "\n".join(block["text"] for block in content if "text" in block)
    return {"interpretation_topic": read_interpretation_topic(analysis)}


def save_generated_report(args, report, prompt, input_json):
    if args.output.exists():
        raise FileExistsError(f"이미 있는 출력 파일입니다. 새 경로를 지정해 주세요. {args.output}")
    if not args.output.parent.is_dir():
        raise FileNotFoundError(f"출력 디렉터리가 없습니다. {args.output.parent}")

    try:
        import boto3
        from botocore.exceptions import BotoCoreError, ClientError
    except ImportError as error:
        raise RuntimeError("리포트 생성에는 boto3가 필요합니다. python -m pip install boto3") from error

    try:
        session = boto3.Session(profile_name=args.profile, region_name=args.region)
        client = session.client("bedrock-runtime")
        analysis = generate_analysis(client, args.model_id, prompt, input_json)
    except (BotoCoreError, ClientError) as error:
        raise RuntimeError(f"Bedrock 호출에 실패했습니다. {error}") from error

    markdown = render_presentation(report, analysis)
    with args.output.open("x", encoding="utf-8") as output_file:
        output_file.write(markdown + "\n")


def main():
    parser = argparse.ArgumentParser(description="부하 테스트 분석 리포트 미리보기 및 생성")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--preview", action="store_true", help="로컬 미리보기 출력")
    mode.add_argument("--generate", action="store_true", help="Bedrock으로 Markdown 리포트 생성")
    parser.add_argument("--metrics", type=Path, default=REPORT_DIR / "sample_metrics.json", help="입력 JSON 경로")
    parser.add_argument("--region", help="Bedrock 호출 리전")
    parser.add_argument("--profile", help="AWS 프로필 이름")
    parser.add_argument("--model-id", help="Bedrock 모델 ID")
    parser.add_argument("--output", type=Path, help="출력 Markdown 파일 경로")
    args = parser.parse_args()

    if args.generate and not (args.region and args.model_id and args.output):
        parser.error("--generate에는 --region, --model-id, --output이 필요합니다.")

    try:
        report = load_report(args.metrics)
        prompt = (REPORT_DIR / "prompt.md").read_text(encoding="utf-8").strip()
        input_json = json.dumps(build_model_input(report), ensure_ascii=False, indent=2, allow_nan=False)
        if args.generate:
            save_generated_report(args, report, prompt, input_json)
    except (OSError, ValueError, RuntimeError) as error:
        parser.error(str(error))

    if args.generate:
        print(f"리포트를 저장했습니다. {args.output}")
        return

    print(render_presentation(report))
    print("\n## 모델에 보낼 작성 지시\n")
    print(prompt)
    print("\n## 모델에 보낼 입력 JSON\n")
    print(input_json)


if __name__ == "__main__":
    main()
