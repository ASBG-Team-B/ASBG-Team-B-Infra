import json

from forecast import recommend_tasks


def lambda_handler(event, context):
    event_id = event["event_id"]
    past_peaks = event.get("past_peaks")
    if past_peaks is None:
        past_peaks = []

    recommendation = recommend_tasks(
        past_peaks=past_peaks,
        scenario_rps=event.get("scenario_rps"),
    )

    result = {
        "event_id": event_id,
        "opens_at": event.get("opens_at"),
        "dry_run": True,
        **recommendation,
    }
    print(json.dumps(result, ensure_ascii=False))
    return result


if __name__ == "__main__":
    sample_event = {
        "event_id": "rehearsal-01",
        "opens_at": "2026-12-15T20:00:00+09:00",
        "past_peaks": [],
        "scenario_rps": 150,
    }
    lambda_handler(sample_event, None)
