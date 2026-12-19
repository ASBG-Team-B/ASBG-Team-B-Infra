예매 시스템 부하 테스트의 해석 주제를 하나 고른다. `interpretation_topic` 키 하나를 가진 JSON 객체로 출력한다. 예시 형식은 `{"interpretation_topic": "different_winners"}`다.

`analysis_facts.lowest_http_response_p95_runs`와 `analysis_facts.lowest_15s_unconfirmed_rate_runs`를 비교한다.

- `different_winners` · 두 목록에 회차가 있고 공통 회차가 없을 때
- `shared_winner` · 두 목록에 공통 회차가 있을 때
- `measurement_scope` · 한 목록이라도 비어 있을 때
