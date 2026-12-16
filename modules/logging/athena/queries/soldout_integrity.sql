-- 재고 정합성 보조 (프로젝트 목표2: 정확히 N장만 판매되는가)
-- 아이템별 확정 차감 건수·수량과 복구 건수
-- {{RUN_ID}} 를 분석할 k6 실행 회차로 바꿔서 실행
--
-- ※ 주의: 실데이터에서 stock_restore 로그는 run_id='none' 으로 남는다(워커 복구 경로).
--   따라서 차감(deduct)은 회차로 필터하고, 복구(restore)는 회차 필터 없이
--   당일 전체를 아이템별로 집계해 합친다. (단일 run_id 필터로는 복구가 전부 누락됨)
WITH deducts AS (
  SELECT
    ticket_item_id,
    count_if(result = 'CONFIRMED')                      AS confirmed_deducts,
    count_if(result = 'SOLD_OUT')                       AS sold_out,
    sum(CASE WHEN result = 'CONFIRMED' THEN quantity
             ELSE 0 END)                                AS confirmed_qty
  FROM ticketing_logs.app_metrics
  WHERE dt = date_format(current_date, '%Y-%m-%d')
    AND metric = 'stock_deduct'
    AND run_id = '{{RUN_ID}}'
  GROUP BY ticket_item_id
),
restores AS (
  SELECT
    ticket_item_id,
    count(*)                                            AS restores,
    sum(quantity)                                       AS restored_qty
  FROM ticketing_logs.app_metrics
  WHERE dt = date_format(current_date, '%Y-%m-%d')
    AND metric = 'stock_restore'
    AND result = 'RESTORED'
  GROUP BY ticket_item_id
)
SELECT
  coalesce(d.ticket_item_id, r.ticket_item_id)          AS ticket_item_id,
  coalesce(d.confirmed_deducts, 0)                      AS confirmed_deducts,
  coalesce(d.sold_out, 0)                               AS sold_out,
  coalesce(d.confirmed_qty, 0)                          AS confirmed_qty,
  coalesce(r.restores, 0)                               AS restores,
  coalesce(r.restored_qty, 0)                           AS restored_qty,
  coalesce(d.confirmed_qty, 0) - coalesce(r.restored_qty, 0) AS net_sold_qty
FROM deducts d
FULL OUTER JOIN restores r ON d.ticket_item_id = r.ticket_item_id
ORDER BY ticket_item_id;
-- ※ 초과 판매 여부는 net_sold_qty (확정수량 - 복구수량) 를 DynamoDB ticket-stock 의
--   초기 수량과 대조해 확정 (지표 로그만으로는 capacity 를 모름 → 재고 파트와 교차 검증)
-- ※ 복구(restore)에는 run_id 가 없어 '당일 전체'로 집계된다. 즉 같은 날 여러 회차가
--   같은 ticket_item_id 를 건드리면 restores 가 섞인다. 실데이터처럼 회차마다 전용
--   아이템(T-MAIN-SHARD1/4/8 등)을 쓰면 아이템 식별자가 곧 회차 격리 역할을 한다.
--   FULL OUTER JOIN 은 차감 없는 복구(고아 복구=이상 징후)를 일부러 드러내기 위한 것.
