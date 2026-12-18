import argparse
import json
from pathlib import Path


REPORT_DIR = Path(__file__).resolve().parent
CHART_METRICS = (
    "http_request_p95_ms",
    "api_p95_ms",
    "stock_deduct_p95_ms",
    "confirmed_p95_ms",
    "accept_to_result_p95_s",
    "sold_out_p95_ms",
)
ANALYSIS_SECTIONS = (
    ("conclusion", "## 핵심 결론"),
    ("evidence", "## 수치 근거와 해석"),
    ("limitations", "## 한계와 다음 확인"),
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


def render_comparison_table(report):
    runs = report["runs"]
    rows = [
        ["지표"] + [table_cell(run["label"]) for run in runs],
        ["---"] + ["---:"] * len(runs),
    ]

    for metric in report["metrics"]:
        label = metric["label"]
        if metric.get("unit"):
            label = f"{label} ({metric['unit']})"
        values = [table_cell(run["values"].get(metric["key"])) for run in runs]
        rows.append([table_cell(label)] + values)

    return "\n".join("| " + " | ".join(row) + " |" for row in rows)


def render_metric_chart(report):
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

        labels = [" ".join(run["label"].split()) for run in report["runs"]]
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


def render_unconfirmed_rate_chart(report):
    rows = []
    has_valid_rate = False

    for run in report["runs"]:
        label = " ".join(run["label"].split())
        values = run["values"]
        accepted = whole_number_count(values.get("accepted_requests"))
        unconfirmed = whole_number_count(values.get("no_result_within_15s"))

        if (
            accepted is None
            or unconfirmed is None
            or accepted <= 0
            or not 0 <= unconfirmed <= accepted
        ):
            rows.append(f"{label}  미확인")
            continue

        has_valid_rate = True
        rate = unconfirmed / accepted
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


def render_presentation(report, analysis=None):
    sections = [f"# {report['source']}"]
    conclusion, *supporting_sections = ANALYSIS_SECTIONS
    if analysis is not None:
        key, heading = conclusion
        sections.extend((heading, analysis[key]))

    sections.extend(("## 실측 차트", render_metric_chart(report)))
    unconfirmed_rate_chart = render_unconfirmed_rate_chart(report)
    if unconfirmed_rate_chart is not None:
        sections.append(unconfirmed_rate_chart)
    if analysis is not None:
        for key, heading in supporting_sections:
            sections.extend((heading, analysis[key]))

    sections.extend((
        "## 실험 조건",
        render_test_conditions(report),
        "## 전체 지표",
        render_comparison_table(report),
    ))
    return "\n\n".join(sections)


def generate_analysis(client, model_id, prompt, input_json):
    response = client.converse(
        modelId=model_id,
        system=[{"text": prompt}],
        messages=[{"role": "user", "content": [{"text": input_json}]}],
        inferenceConfig={"maxTokens": 2000},
    )

    stop_reason = response.get("stopReason")
    if stop_reason != "end_turn":
        raise RuntimeError(f"Bedrock 리포트 생성이 완료되지 않았습니다. 종료 사유는 {stop_reason}입니다.")

    content = response.get("output", {}).get("message", {}).get("content", [])
    analysis = "\n".join(block["text"] for block in content if "text" in block).strip()
    if not analysis:
        raise RuntimeError("Bedrock 응답에 분석 본문이 없습니다.")
    lines = analysis.splitlines()
    if len(lines) >= 3 and lines[0].lower() in ("```json", "```") and lines[-1] == "```":
        analysis = "\n".join(lines[1:-1])

    try:
        sections = json.loads(analysis)
    except json.JSONDecodeError as error:
        raise ValueError("Bedrock 분석 본문을 JSON으로 읽을 수 없습니다.") from error
    if not isinstance(sections, dict):
        raise ValueError("Bedrock 분석 본문은 JSON 객체여야 합니다.")
    return {key: require_text(sections, key, "Bedrock 분석 본문").strip() for key, _ in ANALYSIS_SECTIONS}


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
        input_json = json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False)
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
