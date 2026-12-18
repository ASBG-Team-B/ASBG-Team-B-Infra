import argparse
import csv
import json
import re
import subprocess
import sys
from math import isfinite
from pathlib import Path
from shutil import copyfile
from tempfile import TemporaryDirectory

from generate_report import require_records, require_text


EXECUTION_ID = re.compile(r"run-[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}")
K6_METRICS = {
    "shards": ("샤드 수", "개"),
    "stock": ("초기 재고", "장"),
    "target_rps": ("목표 유입량", "RPS"),
    "accepted_requests": ("예매 접수", "건"),
    "no_result_within_15s": ("15초 안에 결과 없음", "건"),
    "http_request_p95_ms": ("k6 HTTP 응답 p95", "ms"),
}
ATHENA_COLUMNS = {
    "p95_ms": ("stock_deduct_p95_ms", "Athena 재고 차감 p95", "ms", float),
    "conflicts": ("stock_conflicts", "재고 차감 충돌 수", "건", int),
    "shard_misses": ("stock_shard_misses", "빈 샤드 탐색 횟수", "회", int),
}


def read_athena_rows(path):
    rows = {}
    with path.open(encoding="utf-8-sig", newline="") as source:
        reader = csv.DictReader(source, strict=True)
        required = {"run_id", "shards", *ATHENA_COLUMNS}
        missing = required.difference(reader.fieldnames or [])
        if missing:
            raise ValueError(f"Athena CSV에 필요한 열이 없습니다. {', '.join(sorted(missing))}")

        for row in reader:
            location = f"Athena CSV {reader.line_num}행"
            if None in row or None in row.values():
                raise ValueError(f"{location}의 열 개수가 맞지 않습니다.")
            run_id = require_text(row, "run_id", location).strip()
            if run_id in rows:
                raise ValueError(f"Athena CSV에 중복된 회차 ID가 있습니다. {run_id}")

            shards = int(row["shards"])
            if shards < 1:
                raise ValueError(f"{location}의 shards는 양의 정수여야 합니다.")
            values = {}
            for column, (key, _, _, convert) in ATHENA_COLUMNS.items():
                raw = row[column].strip()
                if not raw:
                    values[key] = None
                    continue
                value = convert(raw)
                if not isfinite(value) or value < 0:
                    raise ValueError(f"{location}의 {column}은 0 이상의 유한한 수여야 합니다.")
                values[key] = value
            rows[run_id] = (shards, values)
    return rows


def athena_skip_reason(run_id, athena_rows, sample):
    if sample:
        if not run_id.startswith("sample-"):
            return "--sample 모드에서는 sample- 접두사가 있는 회차만 병합합니다."
    elif run_id.startswith("sample-"):
        return "샘플 회차를 병합하려면 --sample을 지정하세요."
    elif not EXECUTION_ID.fullmatch(run_id):
        return "run-<UUID> 형식의 실행 ID가 없어 동일한 실행인지 확인할 수 없습니다."

    if run_id not in athena_rows:
        return "Athena CSV에 동일한 run_id가 없습니다."
    return None


def build_report(k6_path, athena_path, *, sample=False):
    k6 = json.loads(k6_path.read_text(encoding="utf-8-sig"))
    if not isinstance(k6, dict):
        raise ValueError("k6 JSON의 최상위 값은 객체여야 합니다.")
    source = require_text(k6, "source", "k6 JSON")
    conditions = k6.get("test_conditions")
    if not isinstance(conditions, dict):
        raise ValueError("k6 JSON의 test_conditions는 객체여야 합니다.")

    athena_rows = read_athena_rows(athena_path)
    missing_values = {key: None for key, _, _, _ in ATHENA_COLUMNS.values()}
    runs = []
    seen_run_ids = set()
    for run in require_records(k6, "runs"):
        run_id = require_text(run, "run_id", "k6 회차").strip()
        label = require_text(run, "label", run_id)
        if run_id in seen_run_ids:
            raise ValueError(f"k6 JSON에 중복된 회차 ID가 있습니다. {run_id}")
        seen_run_ids.add(run_id)

        shards = run.get("shards")
        if type(shards) is not int or shards < 1:
            raise ValueError(f"{run_id}의 shards는 양의 정수여야 합니다.")
        values = {key: run.get(key) for key in K6_METRICS}
        for key, value in values.items():
            if value is not None and (
                type(value) not in (int, float) or not isfinite(value) or value < 0
            ):
                raise ValueError(f"{run_id}의 {key}는 0 이상의 유한한 수 또는 null이어야 합니다.")

        result = {"run_id": run_id, "label": label, "values": values}
        reason = athena_skip_reason(run_id, athena_rows, sample)
        if reason:
            values.update(missing_values)
            result["athena_skip_reason"] = reason
            print(f"{run_id}: Athena 병합 생략 — {reason}", file=sys.stderr)
        else:
            athena_shards, athena_values = athena_rows[run_id]
            if athena_shards != shards:
                raise ValueError(f"{run_id}의 샤드 수가 다릅니다. k6 {shards}, Athena {athena_shards}")
            values.update(athena_values)
        runs.append(result)

    metrics = [
        {"key": key, "label": label, "unit": unit} for key, (label, unit) in K6_METRICS.items()
    ]
    metrics.extend(
        {"key": key, "label": label, "unit": unit}
        for key, label, unit, _ in ATHENA_COLUMNS.values()
    )
    return {"source": source, "test_conditions": conditions, "metrics": metrics, "runs": runs}


def run_generator(args, snapshot):
    generator = Path(__file__).with_name("generate_report.py")
    command = [sys.executable, str(generator), "--metrics", str(snapshot)]
    if args.generate:
        command.extend([
            "--generate", "--region", args.region, "--model-id", args.model_id,
            "--output", str(args.output),
        ])
        if args.profile:
            command.extend(["--profile", args.profile])
    else:
        command.append("--preview")
    return subprocess.run(command).returncode


def main():
    parser = argparse.ArgumentParser(description="k6와 Athena 결과를 합쳐 분석 리포트 생성")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--preview", action="store_true", help="AWS 호출 없이 로컬 미리보기 출력")
    mode.add_argument("--generate", action="store_true", help="Bedrock으로 Markdown 리포트 생성")
    parser.add_argument("--k6-json", type=Path, required=True, help="회차별 k6 결과 JSON")
    parser.add_argument("--athena-csv", type=Path, required=True, help="Athena 샤드 비교 집계 CSV")
    parser.add_argument("--sample", action="store_true", help="sample- 회차 ID를 가진 샘플 데이터끼리만 병합")
    parser.add_argument("--report-input", type=Path, required=True, help="병합한 리포트 입력 JSON 저장 경로")
    parser.add_argument("--region", help="Bedrock 호출 리전")
    parser.add_argument("--profile", help="AWS 프로필 이름")
    parser.add_argument("--model-id", help="Bedrock 모델 ID")
    parser.add_argument("--output", type=Path, help="출력 Markdown 파일 경로")
    args = parser.parse_args()

    if args.generate and not (args.region and args.model_id and args.output):
        parser.error("--generate에는 --region, --model-id, --output이 필요합니다.")

    paths = [args.k6_json, args.athena_csv, args.report_input]
    if args.generate:
        paths.append(args.output)
    try:
        if len({path.resolve() for path in paths}) != len(paths):
            raise ValueError("k6 JSON, Athena CSV, 리포트 입력 JSON과 Markdown은 서로 다른 경로여야 합니다.")
        report = build_report(args.k6_json, args.athena_csv, sample=args.sample)
        report_json = json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False)
        with TemporaryDirectory(dir=args.report_input.parent) as temp_dir:
            snapshot = Path(temp_dir) / "metrics.json"
            snapshot.write_text(report_json + "\n", encoding="utf-8")
            # Publish a complete copy while keeping this invocation's generator input private.
            export = Path(temp_dir) / "export.json"
            copyfile(snapshot, export)
            export.replace(args.report_input)
            return run_generator(args, snapshot)
    except (OSError, ValueError, csv.Error) as error:
        parser.error(str(error))

if __name__ == "__main__":
    sys.exit(main())
