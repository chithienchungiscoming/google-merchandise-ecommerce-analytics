# Final Analytical Scope — authoritative v1.0

Effective: 2026-12-08 (Asia/Bangkok). Owner đã phê duyệt hướng phân tích trong yêu cầu “Project CLOSURE & Project — FINAL ANALYTICAL GOVERNANCE”. Project đóng về analytical governance; Project hoàn tất bằng bộ specification này. Project chưa thực thi và không được thực thi trong nhiệm vụ này.

## Authority và navigation

Bộ `docs/governance/` supersede các proposal/review cũ về quy tắc triển khai; không thay thế hay sửa raw evidence. Quyết định approved xem [decision log](ANALYTICAL_DECISION_LOG_FINAL.md); corrections xem [errata](VALIDATION_ERRATA.md). Thứ tự authority: owner-approved request → final decision log/scope → metric dictionary/model/plan/acceptance. Nếu implementation phát hiện material contradiction, báo exception; không tự đổi business rule.

| Document | Nội dung duy nhất được quản lý tại đây |
|---|---|
| [METRIC_DICTIONARY.md](METRIC_DICTIONARY.md) | Metric contract, eligibility, date/filter scope và decomposition |
| [ANALYTICAL_DECISION_LOG_FINAL.md](ANALYTICAL_DECISION_LOG_FINAL.md) | Approved choices, implementation conventions, supersession |
| [DATA_MODEL_SPECIFICATION.md](DATA_MODEL_SPECIFICATION.md) | Facts/dimensions, relationships, slicers và filter tests |
| [PHASE_3_IMPLEMENTATION_PLAN.md](PHASE_3_IMPLEMENTATION_PLAN.md) | Dependency pipeline và complete local export |
| [DATA_VALIDATION_ACCEPTANCE_CRITERIA.md](DATA_VALIDATION_ACCEPTANCE_CRITERIA.md) | Evidence anchors, exact gates và unknown-to-be-measured tests |
| [VALIDATION_ERRATA.md](VALIDATION_ERRATA.md) | Claims superseded và supporting SQL/outputs |

## Main Business Question — approved verbatim

**How effectively does Google Merchandise Store convert recorded website traffic into identified commercial outcomes, and which opportunities should be prioritized for further investigation?**

Đối tượng là historical obfuscated GA4 sample, không phải hiệu suất hiện tại của cửa hàng hoặc accounting truth. “Opportunities” là ưu tiên điều tra/thử nghiệm, không phải chứng minh causal uplift.

| BQ | Approved question | Deliverable phân tích / metric families |
|---|---|---|
| BQ1 | What drives recorded commercial performance and its changes over time? | 92d commercial scorecard, quality overlay, revenue driver tree và temporal decomposition |
| BQ2 | Where do observed and identified-order conversion gaps occur throughout the purchasing journey? | Any-purchase vs identified rates; 3-step observed/identified-terminal paths; 67d cart sensitivity |
| BQ3 | How does commercial performance vary across observable traffic and visitor segments? | Device, new/returning sessions; optional segments qua evidence gates |
| BQ4 | Which products and basket characteristics contribute to recorded commercial performance? | Representative-event item sales, recorded line categories, units/lines/unique-products và basket performance |
| BQ5 | Which observed performance gaps deserve further business investigation and testing? | Synthesis của BQ1–BQ4; không là workstream data/ML riêng |

## Scope boundaries

**Core:** full 92-day commercial analysis (2020-11-01–2021-01-31); driver tree và temporal decomposition; behavioral/identified commercial outcomes; 3-step valid subsequence; device/new-returning sessions; representative-event product sales mix; recorded transaction-line category performance với classification limitations; basket size/performance; evidence-based prioritization.

**Supporting:** 67-day (2020-11-26–2021-01-31) 4-step cart funnel theo event-window; strict/non-strict sensitivity; cohort-intersection checkout-event coverage. Giữ full 92d population riêng, không globally loại 25 ngày đầu.

**Optional:** geography, first-user acquisition, repeat purchasing profiles, basket co-occurrence, conditional commercial revenue scenarios. Chỉ thêm khi phục vụ BQ, core sẵn sàng và evidence gates trong acceptance criteria đã đạt. Không mặc định tạo optional marts/dashboards.

**Deferred:** event-derived session acquisition proxies. Không xây dimension/event-derived attribution trong core; giữ raw fields trong staging nếu sẵn có để lineage, không dùng trong business metrics.

**Out-of-scope:** unsupported product conversion rankings, CAC/ROAS/profitability/net sales, causal attribution, long-term customer LTV, Machine Learning. Không yêu cầu thêm domain research hoặc production platform integration.

## Interpretation và prioritization

- Core coverage luôn đặt cạnh business totals: identified/unidentified purchase events và sessions theo kỳ/segment; ghi nhận không đầy đủ không mặc định là kinh doanh giảm.
- `view_item` gọi là “recorded product-view event”, không tự khẳng định PDP view hoặc duy nhất một sản phẩm. Không ghi nhận step không chứng minh abandoned cart/checkout hay UX lỗi.
- Product category là recorded transaction-line label, không official stable taxonomy. Multi-category exposure phải đo, không xóa/ép mode.
- BQ5 tạo bảng: observed gap; BQ/source metric; population/window; magnitude/sample size; DQ/sensitivity; plausible hypotheses; suggested investigation/test; success metric. Xếp ưu tiên High/Medium/Low theo magnitude + reliability + relevance; kèm rationale, không dùng weighted score tùy ý. Không cộng các gaps có overlap.
- Temporal/segment association không causal. Conditional scenarios là optional, mọi inputs chưa quan sát phải ghi assumption; không nhân behavioral completion gap trực tiếp với AOV thành forecast.

## Definition of done và next boundary

Project hoàn tất khi bảy tài liệu cross-reference nhất quán, historical artifacts giữ nguyên, README/status trỏ vào bộ này. Không cần thêm profiling/query để hoàn tất governance.

Project thực hiện theo [plan](PHASE_3_IMPLEMENTATION_PLAN.md), gồm các phép đo mới được nêu rõ là chưa có kết quả (identified-terminal sensitivity, category exposure, boundary/filter tests). Không được invent số expected cho chúng. Không production tables, transformations hay analytical queries được tạo/chạy trong Project.
