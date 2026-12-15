from math import ceil
from statistics import median


def recommend_tasks(past_peaks, scenario_rps=None):
    """Use at least three historical peaks, falling back to a positive scenario RPS."""
    history_count = len(past_peaks)
    if history_count >= 3:
        forecast_rps = median(past_peaks)
        source = "history"
    elif scenario_rps is not None and scenario_rps > 0:
        forecast_rps = scenario_rps
        source = "scenario"
    elif scenario_rps is not None:
        return {"decision": "skip", "reason": "invalid_scenario_rps"}
    elif history_count > 0:
        return {"decision": "skip", "reason": "insufficient_history"}
    else:
        return {"decision": "skip", "reason": "missing_traffic_input"}

    # 여유율 20%, 태스크당 50 RPS, 허용 범위 1~4개
    raw_tasks = ceil(forecast_rps * 1.2 / 50)
    return {
        "source": source,
        "forecast_rps": forecast_rps,
        "raw_tasks": raw_tasks,
        "recommended_tasks": max(1, min(raw_tasks, 4)),
    }


if __name__ == "__main__":
    print(recommend_tasks([100, 120], scenario_rps=150))
