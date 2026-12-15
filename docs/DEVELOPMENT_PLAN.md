# abap-dyn-io v2 开发计划

> 依据：2026-12 评审 + OOD 设计 + 接口重设计讨论 + AnyTabUpdateTask 借鉴。
> 代码未上线，接口/命名/语义均可自由变更；本计划是唯一的执行基线。

## 0. 决策记录（已锁定）

| # | 决策 | 内容 |
|---|---|---|
| D1 | 项目名 | 仓库 `abap-dyn-io`，SAP 包 `ZABAP-DYN-IO`，README 定位"面向 AI agent 的 ABAP 动态读写工具集" |
| D2 | SAP 侧命名 | 函数组 `ZAI_DYN` 保留（S_RFC 授权范围）；FM 统一进 `ZFM_DYN_` 家族：`ZFM_DYN_TABLE_WRITE`（不变）/ `ZFM_DYN_TABLE_QUERY` / `ZFM_DYN_ABAP_RUN`；编排器类与 FM 同名镜像：`ZCL_DYN_TABLE_WRITE` / `ZCL_DYN_TABLE_QUERY` / `ZCL_DYN_ABAP_RUN`；`ZDYN_*`/`ZIF_DYN_*` 前缀不变 |
| D3 | 返回协议 | 三个 FM 统一信封 `ZDYN_S_RESULT`（success/msg_no/message/count/log_id）；**废除** `E:`/`OK:` 前缀协议、`ET_RETURN`、query 的 `{"ERROR":...}` |
| D4 | FM 签名 | `TABLES` 参数现代化（deep 类型，目标 ABAP Platform 816 支持）；query 的 OPTIONS → `IV_WHERE TYPE string`；FIELDS 拆输入/输出 |
| D5 | 架构 | 三个 FINAL 编排器 + 7 个注入接口 + 5 个写策略（书中 OOD：DIP/LSP/CRP 落地，测试替身走接口不走继承） |
| D6 | 审计 | 双通道：BAL（元数据，常开）+ ACID 检查点组 `ZDYN_CONTROL` 的 LOG-POINT（完整载荷，SAAB 按需开）；`ES_RESULT-LOG_ID` 回传关联号 |
| D7 | 安全红线 | query 加 `S_TABU_DIS 03`；规则表 `ZDYN_TAB_RULES` 双向自引用排除；仅 `TRANSP` 可写；`MANDT ≠ sy-mandt` 报错；`IV_DATA` 字节上限 |
| D8 | 写行为 | 错误从 fail-fast 改为**全量收集** `ET_ERRORS`（有错全不写）；P 模式改 `UPDATE SET` 直写（借鉴 AnyTabUpdateTask，去掉读-合并-写） |
| D9 | 查询行为 | 规则表增列 `QUERY_MAX_ROW`（按表收口）；列子集分页排序改"主键列+所选列"保证稳定 |
| D10 | 非目标 | 合并 FM、异步更新任务写（技术储备，记 README）、专用元数据 FM、内表分组工具、runner 语句黑名单（安全剧场：嵌套 GENERATE 可绕过，防线在授权+client 隔离+审计）、写路径行级锁（动态表无标准锁对象，文档说明 last-write-wins） |
| D11 | 工程与消费体验 | abaplint 接入 GitHub Actions CI；`ZDYN_TAB_RULES` 带 TOBJ 表维护对话框随包传输；部署清单含 SLG2 清理 job 与专用 RFC 用户建议；README 附 pyrfc 示例与 JSON Schema；query 允许 TRANSP+VIEW、writer 仅 TRANSP；兼容范围 = ABAP Platform 私有部署（不声明 ABAP Cloud 兼容） |
| D12 | 开发环境 | **git 唯一事实源，a4h（ABAP Platform 816）为验证区**；对象创建/修改/激活/aUnit/ATC/读表/ST22 经 sap-for-agents 执行，全量同步走 abapGit 拉取，阶段收尾 diff=0；GUI 手工项仅 SLG0/SAAB/STAUTHTRACE/SUIM。详见 DEV_ENVIRONMENT.md |

## 1. 目标架构

```
RFC 薄壳（签名 v2）                 编排层（FINAL，依赖注入）            领域服务（接口 + SAP 实现）
ZFM_DYN_TABLE_WRITE ──► ZCL_DYN_TABLE_WRITE ─┬─ ZIF_DYN_ROW_SOURCE  ◄══ ZCL_DYN_JSON_ROWS（逻辑保留）
                                             ├─ ZIF_DYN_TABLE_META  ◄══ ZCL_DYN_META_DDIC
                                             ├─ ZIF_DYN_RULE_SOURCE ◄══ ZCL_DYN_RULE_DB
                                             ├─ ZIF_DYN_AUTHORITY   ◄══ ZCL_DYN_AUTH_SAP
                                             ├─ ZIF_DYN_AUDIT       ◄══ ZCL_DYN_AUDIT_BAL
                                             └─ ZIF_DYN_WRITE_MODE  ◄══ ZCL_DYN_INSERT/_UPDATE/_DELETE
                                                                          /_MODIFY/_PATCH
ZFM_DYN_TABLE_QUERY ──► ZCL_DYN_TABLE_QUERY（六步编排保留，换注入）
ZFM_DYN_ABAP_RUN ─────► ZCL_DYN_ABAP_RUN（只需 AUTHORITY + AUDIT）

共用：ZIF_DYN_MSG_NO（号段常量）、ZCL_DYN_MESSAGE（无前缀渲染）、ZDYN_S_RESULT、ACID ZDYN_CONTROL
```

## 2. 对象清单（相对现仓库）

| 处置 | 对象 |
|---|---|
| **新建-接口** | `ZIF_DYN_MSG_NO`、`ZIF_DYN_ROW_SOURCE`、`ZIF_DYN_TABLE_META`、`ZIF_DYN_RULE_SOURCE`、`ZIF_DYN_AUTHORITY`、`ZIF_DYN_AUDIT`、`ZIF_DYN_WRITE_MODE` |
| **新建-类** | `ZCL_DYN_META_DDIC`、`ZCL_DYN_RULE_DB`、`ZCL_DYN_AUTH_SAP`、`ZCL_DYN_AUDIT_BAL`、`ZCL_DYN_INSERT`、`ZCL_DYN_UPDATE`、`ZCL_DYN_DELETE`、`ZCL_DYN_MODIFY`、`ZCL_DYN_PATCH` |
| **新建-DDIC** | `ZDYN_S_RESULT`、`ZDYN_S_ROW_ERROR`+`ZDYN_T_ROW_ERROR`、`ZDYN_T_FIELDNAME`、`ZDYN_S_FIELD_META`+`ZDYN_T_FIELD_META`、ACID `ZDYN_CONTROL` |
| **重写** | `ZCL_DYN_TABLE_WRITER`→`ZCL_DYN_TABLE_WRITE`（编排+拆步）；`ZCL_DYN_TAB_QUERY`→`ZCL_DYN_TABLE_QUERY`（换注入，六步保留）；`ZCL_ABAP_RUNNER`→`ZCL_DYN_ABAP_RUN`；`ZCL_DYN_MESSAGE`（去前缀） |
| **改造** | `ZCL_DYN_JSON_ROWS`（提接口、类型迁到接口）；`ZDYN_TAB_RULES`（+`QUERY_MAX_ROW` 列）；`ZDYN_MSG`（新增 535-537、609-610，改 504 文本） |
| **改造-签名** | 三个 FM：改名进 `ZFM_DYN_` 家族（D2）、去 `ET_RETURN`、去 `TABLES`、`IV_TEST`→`IV_DRYRUN`/`IV_RUNMODE`、参数名归一 `IV_/ET_` 风格、加 `ES_RESULT`（见 D3/D4） |
| **删除** | `ZDYN_RFC_DB_FLD`（被 FIELDNAME/FIELD_META 替代）；旧三个类替换后删除；SUSH 中 2 个旧 FM 名记录重建 |

### 命名约定

- 家族前缀：`ZFM_DYN_*`（RFC 壳）/ `ZCL_DYN_*`（实现）/ `ZIF_DYN_*`（抽象）/ `ZDYN_*`（DDIC/消息）；编排器类与 FM 同名镜像，壳↔编排器关系可 grep；
- 全词优先，禁用歧义缩写（WS=Web Service、WM=仓库管理等 SAP 碰撞词不用）；
- 实现类后缀标真实技术来源（`_DDIC`/`_DB`/`_SAP`/`_BAL`），与测试 stub 天然区分；策略类名 = 它执行的动作（INSERT/UPDATE/DELETE/MODIFY/PATCH）；接口跟领域概念命名（`WRITE_MODE` 对应 `IV_MODE`），不跟设计模式术语；
- 方法参数 `IV_/EV_/ET_/IS_/ES_/IO_/IR_`，局部变量 `LV_/LS_/LT_/LO_/LR_`，类内常量 `C_`，类型 `TY_/TT_`，测试类 `LTCL_*`、替身 `LCL_*_STUB`；
- JSON 键 = 目标表字段名大写原样（对外契约不变）。

## 3. 阶段计划

> 每阶段完成即提交 git；测试随阶段先行（先固化意图再实现），阶段 7 为回归收尾。
> 验证通道：各阶段"激活 / 单测 / 检查"均在 a4h 经 sap-for-agents 执行（D12），操作映射与同步规则见 [DEV_ENVIRONMENT.md](DEV_ENVIRONMENT.md)。

### 阶段 0：工作区与骨架（0.5d）

- [x] `ZDYN_TOOL` 内 `git init`，基线迁入并改名完成（提交 0c9c507：`.abapgit.xml` NAME → `ZABAP-DYN-IO`、README 标题/命名段落、`package.devc.xml` CTEXT；`.gitattributes` 锁定 LF）
- [x] `abaplint.json` 保留并加规则（新增 `indentation`；命名由 `allowed_object_naming` + 命名约定小节约束）；本地 lint 0 issue / 30 文件
- [x] GitHub Actions：abaplint 官方 action workflow 已入库（`.github/workflows/abaplint.yml`，推送远端后生效）
- [x] 开发环境文档 [DEV_ENVIRONMENT.md](DEV_ENVIRONMENT.md) 入库；a4h 连通性冒烟完成（2026-12-14：对象创建/激活 + abapgit 引擎导入带测试类的类 + aUnit 4/4 绿；包重建到 HOME 软件组件修 cloud 语法版本问题；网关 msag 写入缺陷与 devclass 连字符校验缺口已记录，见 DEV_ENVIRONMENT.md §2/§6/§8）
- [x] 包 `ZABAP-DYN-IO` 已在 a4h 创建并完成对象挂载冒烟（2026-12-14：连字符包名实测可用，见 DEV_ENVIRONMENT.md §7）
- [x] 清理临时目录 `_extract_anytab`（参考库不引入代码）
- DoD：abaplint 对基线代码通过；git 首提交

### 阶段 1：DDIC 层（1d）

- [x] 新建结构/表类型：`ZDYN_S_RESULT`、`ZDYN_S_ROW_ERROR`/`ZDYN_T_ROW_ERROR`、`ZDYN_T_FIELDNAME`、`ZDYN_S_FIELD_META`/`ZDYN_T_FIELD_META`（2026-12-14 经典 DDIC abapGit XML ×6，经 `Z_DYN_IMPORT_ABAPGIT` 导入 a4h，全部激活）
- [x] `ZDYN_TAB_RULES` 加列 `QUERY_MAX_ROW`（INT4，0=默认 100000，只降不升）
- [x] `ZDYN_TAB_RULES` TOBJ 维护对象随包传输（`zdyn_tab_rules.tobj.xml` 已入库并导入）；**边界修正**：abapGit/OBJ_GENERATE 只登记维护对象，SM30 对话框生成为部署后一次性 SE54 步骤（记入 DEV_ENVIRONMENT.md §5），原"消灭 SE11 手工步骤"预期据此修正
- [x] `ZDYN_MSG` 号段扩充：535 数据字节超限、536 跨 client 写拒绝、537 规则表自写拒绝；609 无 `S_TABU_DIS 03` 授权、610 规则表查询拒绝；504 文本改为"仅 TRANSP 可写"；中英双语文本齐（XML 重建为规范格式：行内 `<ARBGB>` + `<T100_TEXTS>` 翻译容器）
- [x] ACID 检查点组 `ZDYN_CONTROL` → **改手工项**（ACID 无 API：abapGit 不支持、无 RFC/ADT 通道；挪 DEV_ENVIRONMENT.md §5，SAAB 建 LOG-POINT ID：WRITE_REQ / QUERY_REQ / RUN_REQ）
- 删除 `ZDYN_RFC_DB_FLD` → **挪阶段 6**（其引用在 v1 query FM 的冻结签名内，阶段 1 删除会破坏函数组激活；与 FM 删建同批处理）
- DoD：DDIC 激活通过（8 对象 a4h 全部 active ✓）；abaplint 0 issue / 37 文件 ✓

### 阶段 2：接口与常量层（0.5d）

- [x] `ZIF_DYN_MSG_NO`：500-537 / 600-610 / 700-711 号段常量（2026-12-15，61 条语义名 `c_no_*` / `c_no_q_*` / `c_no_r_*`，号段以 msag XML 为准）
- [x] `ZIF_DYN_ROW_SOURCE`：`parse( iv_data )` + 行集合类型（ty_pair/tt_pairs/ty_row/tt_rows/ty_result 权威定义迁入接口；parse 由类方法改为实例方法，供注入）
- [x] `ZIF_DYN_TABLE_META`：`get_table_meta` / `get_key_fields` / `get_struct_descr` / `build_key_where`（含转义）/ `build_literal`（SET 值字面量）；类型归口 `ty_table_meta` / `ty_key_fields` / `tt_key_fields`；可失败方法统一 `ev_error` 出口不抛异常
- [x] `ZIF_DYN_RULE_SOURCE`：`get_write_rule`（交原始行，505-507 的过期/关停解释归编排器）/ `check_query_allowed`（白+黑+通配+自引用排除一步完成，拒绝时 `ev_no` = 607/608/610）/ `get_query_max`
- [x] `ZIF_DYN_AUTHORITY`：`check_tabu_write(authgrp)` / `check_tabu_read(authgrp)` / `check_s_develop( )`；只答布尔，消息号（508/609/701）归编排器
- [x] `ZIF_DYN_AUDIT`：`log_call( iv_tool, iv_params_summary ) RETURNING rv_log_id`（BAL 元数据通道；LOG-POINT 载荷不经本接口）
- [x] `ZIF_DYN_WRITE_MODE`：`execute( table, rows, meta, key ) RETURNING subrc/error`；跨接口类型引用 `zif_dyn_row_source=>tt_rows` / `zif_dyn_table_meta=>tt_key_fields`；策略只执行 SQL 与 subrc 解释，不 COMMIT/ROLLBACK（事务决策在编排器）
- DoD：接口激活 ✓（2026-12-15 a4h 7/7 active + RTTI describe 解析 OK，挂 A4HK900208）；"每接口有最小 TDD 骨架测试"**边界修正**：INTF 宿主不能含测试类，骨架测试随阶段 3 实现类落地（沿用阶段 1 的边界修正模式）；**通道修正**：INTF 经 `Z_DYN_IMPORT_ABAPGIT` 在 816 必炸（SEO 链传输登记内核 EU651 "Invalid parameter OBJECT/OBJECTCLASS"，见 DEV_ENVIRONMENT.md §2）→ INTF 改走网关 ADT `POST /api/objects/{type}/{name}/create` 端点，7/7 成功

### 阶段 3：基础实现层（1.5d）

- [x] `ZCL_DYN_JSON_ROWS` 实现 `ZIF_DYN_ROW_SOURCE`（2026-12-15，解析逻辑不动，类型引用切到接口全名——abaplint 解析不了 ALIASES 语句，见 DEV_ENVIRONMENT.md §8 #7；**顺手修真 bug**：CONDENSE 只认空格，`\n/\t` 开头的合法 JSON 被误判 512，改为显式剥 BOM + 跳过 RFC 8259 全部空白）
- [x] `ZCL_DYN_META_DDIC`：DD02L/DD03L/RTTI；`build_key_where` 自 `patch_row` 迁移并补强（字符类转义保留；数值白名单裸写 INT1-8/DEC/CURR/QUAN/FLTP/DF16_DEC/DF34_DEC；RAW/STRG 等 539 拒绝；空键清单拒绝）；`build_literal` 同规则（空串 = 显式置空 `''`）；新消息 539/540
- [x] `ZCL_DYN_RULE_DB`：SELECT `ZDYN_TAB_RULES`；`match_rules` 纯函数公开（abaplint check_syntax 不建模友元，测试类直驱）——CP 通配、deny 优先、清空=关闸、自引用双向排除（写 537 / 查 610）；`QUERY_MAX_ROW` 只认精确键行
- [x] `ZCL_DYN_AUTH_SAP`：三个 AUTHORITY-CHECK（写 02 / 读 03 / S_DEVELOP OBJNAME=`ZAI_DYN`）；测试只冒烟（AUTHORITY-CHECK 不可替身，授权正确性阶段 8 STAUTHTRACE 实测）
- [x] `ZCL_DYN_MESSAGE`：去前缀，仅渲染 T100 + detail；error/success 保留语义入口渲染相同；常量池引用（测试用 `zif_dyn_msg_no=>c_*`）；号段常量补 538-540
- [x] `ZCL_DYN_AUDIT_BAL`：BAL_LOG_CREATE（ZDYN/TOOL，extnumber=摘要）→ MSG_ADD（ZDYN_MSG 538）→ DB_SAVE → 返回 BALOGNR（与 `ZDYN_S_RESULT-LOG_ID` 同型，计划里"uuid"的提法据此修正）；SLG0 对象 `ZDYN` 仍为**手工步骤**（阶段 6），未建时优雅返回空
- [x] 附带：v1 `ZCL_DYN_TABLE_WRITER` 引用切到 `zif_dyn_row_source`（a4h 端被用户同步进来的 v1 writer 因 json_rows 接口化编译断链）；v1 各测试类清除 `E:`/`OK:` 前缀断言（7 处）
- DoD：单测全绿 ✓（2026-12-15 a4h 包级 aUnit **70 tests / 0 alerts**；接口先 ADT PUT、类走导入器 A4HK900210）；abaplint 0 issue / 63 文件 ✓；教训：abaplint check_syntax 非全类型检查（ABAP_ENCU 不存在、NUMC 字面量两例漏网），以网关 ADT syntax 端点复核（DEV_ENVIRONMENT.md §8 #7/#8）

### 阶段 4：写策略族（1.5d）

- [x] 接口增补：`ZIF_DYN_WRITE_MODE.execute` 补 `et_row_errors`（ZDYN_T_ROW_ERROR）——冻结时未暴露的缺口：D8 行级错误收集需要行级明细流出策略，单 `ev_error` 不够；批量策略 et_row_errors 非空 = 不执行任何 SQL（有错全不写）
- [x] `ZCL_DYN_INSERT/_UPDATE/_DELETE/_MODIFY`（2026-12-15）：批量动态 SQL（`build_rows` 公开可测）；subrc 语义固化——**INSERT 因 ACCEPTING DUPLICATE KEYS 恒为 0**（计划里"INSERT=重复键跳过"的 4-语义在 ACCEPTING 下不可达，已文档化）/ UPDATE、DELETE 4=目标行不存在 / MODIFY 恒 0
- [x] `ZCL_DYN_PATCH`：逐行 `UPDATE (table) SET (令牌表) WHERE (字符串)` 直写——**动态 SET 必须括号形式**（`SET lt_set` 是真语法错误 "= expected"，abaplint 抓对、a4h 判决实验确认）；META 构造注入；字段型别自 RTTI 组件型别映射（`abap_component.type->type_kind` 解引用，abaplint 漏）；行不存在（WHERE 未命中）→ 行错误 524 进收集器，其余行照写；不再 SELECT 原行；`build_set_clause`/`build_row_where` 公开可测；**sy-tabix 会被行内方法调用冲掉**——首项判断用本地计数器
- [x] 策略单测：META 替身 + 本地结构（`cl_abap_structdescr=>create`，零 DDIC）——转换/行错误收集（518/519）/MANDT 兜底/SET 转义与置空/多字段逗号拼接/WHERE 构造。**边界**：SQL 落库行为（subrc=4 的真表语义）不在单测（无真表），阶段 8 系统冒烟覆盖
- [x] 工厂：随编排器落地（阶段 5，CASE 创建 5 个固定模式）
- DoD：策略单测全绿 ✓（2026-12-15 a4h 包级 aUnit **86 tests / 0 alerts**，A4HK900212）；abaplint 0 issue / 78 文件 ✓；新增真语法教训：动态 SET 括号形式、get_components 解引用、string→C30 传参需 CONV（abaplint check_syntax 三例漏网，ADT syntax 复核兜底）

### 阶段 5：编排器（2.5d）

- [x] `ZCL_DYN_TABLE_WRITE`（FINAL，2026-12-15）：`create( )` 五依赖可选注入（缺省=生产实现）；流程 = 入参校验（500/501/502/535 字节上限 10MB）→ 准入（503/504 仅 TRANSP/505-507/537/508）→ BAL 审计 → 解析 → 行级全量校验（536 异 client/520 键空，收集不中断）→ 有错短路 `et_errors` → 策略工厂 CASE → 错误合并 → commit/rollback 决策；信封 `ZDYN_S_RESULT`（msg_no='000' = 文本型错误，原话在 message）
- [x] `ZCL_DYN_TABLE_QUERY`（FINAL）：六步流水保留换注入；规则准入（607/608/610）+ **609 S_TABU_DIS 03**；`QUERY_MAX_ROW` 收口（compute_limit 只降不升，公开可测）；列子集 ORDER BY = 主键列+所选列去重保序（D9，build_order_by 公开可测）；错误走信封（废 ERROR-JSON）；成功消息 611；`is_ddic_type( )` 守卫（NO_DDIC_TYPE 经典异常 CATCH 不住，a4h 实测）
- [x] `ZCL_DYN_ABAP_RUN`（FINAL）：授权走接口（OBJNAME=ZAI_DYN）；步骤方法化（normalize/check_wrapper/wrap/syntax_check/generate/execute_pool）；`IV_RUNMODE` RUN/GEN/CHK（非法值 712 显式拒绝，v1 静默回落已纠正）；新消息 712
- [x] 编排器单测：writer 15 用例（全路径失败信封 + 536/520 收集 + dryrun 531 + 审计调用）、query 10 用例（白/黑名单/自引用/609/602/NO_DATA/排序/上限）、runner 11 用例（三态全流程 + 710 运行期异常 + ev_out 保留部分值 + 行号换算）
- DoD：单测全绿且零环境依赖 ✓（2026-12-15 a4h 包级 aUnit **123 tests / 0 alerts**，A4HK900214）；abaplint 0 issue / 87 文件 ✓。**边界记录**：① 入口 LOG-POINT 语句延后——ACID 无 API，编译期依赖 SAAB 手工项 ZDYN_CONTROL（阶段 6 部署清单），BAL 审计先行；② writer 策略执行后的 SQL 成功路径（533/534/COMMIT）不在单测（无真表），阶段 8 系统冒烟覆盖；③ query 的 SELECT/JSON 落库行为同上；④ 新真语法教训：方法参数不接受 `TYPE c LENGTH n` 直写（类内局部类型）、RETURNING 不得混入非表达式调用、参数必须按关键字分组、`lines()` 不收 string（strlen）——abaplint/ADT syntax 双通道复核

### 阶段 6：RFC 层接线（1d）

- [x] FM 改名（2026-12-15，先系统后 git）：gateway 删 v1 ×3 → func create 建 v2 ×3（`ZFM_DYN_TABLE_WRITE` 签名 v2 / `ZFM_DYN_TABLE_QUERY` / `ZFM_DYN_ABAP_RUN`，全部 RFC 使能，A4HK900216 + 锁所属 A4HK900186）；**RFC 冒烟 4/4 过**——writer/query 空表名 → 500/600、runner 空源码 → 700、runner 真实执行 → 711 + `ev_out` + 临时池 `%_T0004K`（全链路编排器接线打通）
- [x] `zai_dyn.fugr.xml` 签名 v2（去 ET_RETURN/TABLES、新参数、信封 ZDYN_S_RESULT + et_errors/et_fields/ev_out/ev_prog）——以**桥序列化回吐的 a4h 规范 XML** 对齐本地（先系统后 git）；FM 体 = 薄壳（组装 + 一行调编排器 + 信封搬运）
- [x] 删除 `ZDYN_RFC_DB_FLD`：本地文件删除 + a4h 对象删除（挂 A4HK900204，其锁所属请求）
- [x] SUSH：`zfm_dyn_table_write` 保留，另两条改名 + 内容更新为 `ZFM_DYN_TABLE_QUERY`/`ZFM_DYN_ABAP_RUN`；a4h 遗留两条旧 SUSH 未清（USOBX 校验用函数组名，不影响 S_RFC，阶段 8 STAUTHTRACE 时顺手核）
- [x] README 部署清单 v2 更新（S_RFC 不变 / S_DEVELOP OBJNAME=ZAI_DYN 新值 / S_TABU_DIS 02/03 读写分开 / SLG0+SLG2 / SAAB / 专用 RFC 用户）；runner 权限块 OBJNAME 同步
- DoD：abapGit 反序列化校验通过 ✓（本地文件即 a4h 桥序列化回吐，往返一致）；abaplint 全量通过 ✓（0 issue / 86 文件）。**通道教训入档 DEV_ENVIRONMENT.md §2**：func create 必须带 description；FM 签名 `TYPE c LENGTH n` 过不了保存扫描器（"Parameter LENGTH declares no type"）→ 用 DDIC 元素 char3；RFC 全参数必须 VALUE()（含 IMPORTING 表参数）；删对象会把锁放进所属请求 → 后续写入要带该请求号；桥 serialize 按 `{type,name}` 对象级、tabl 删除要 `?transport=`

### 阶段 7：测试回归与文档定稿（2d）

- [x] 断言改造：按 `msg_no` 断言（阶段 3-5 重写时完成；解析器/替身类的文本断言保留为"少量文本抽查"，常量池引用贯穿）
- [x] 盲区补测（2026-12-15）：`[]` 空数组 → 530、字节上限（10MB repeat 构造）→ 535（writer）；转义含 `'`（META/PATCH 既有用例）；BOM（json_rows 既有）；query 仅 TRANSP+VIEW（**新消息 612**，D11 显式化）。**边界**：PATCH 行不存在（524 落库行为）与 query WHERE 语法错（604 落库行为）需真表，阶段 8 冒烟覆盖
- [x] README v2 全文重写（2026-12-15）：v2 变化对照表、对象清单 ×37、注入架构图、三 FM v2 签名表、模式语义 + P 模式 SET 说明、错误号表（500-540/600-612/700-712）、规则表（QUERY_MAX_ROW）、审计双通道 + SAAB、部署清单 v2、已知限制与风险（16 条逐条标注 v2 修复/保留）、兼容范围声明（ABAP Platform 私有部署，D11）
- [x] 附录 A：三 FM 的 pyrfc 调用示例（含 deep 表参数 dict 列表形态、信封字符型注意、NO_DATA 看结构）；附录 B：`IV_DATA`/`EV_DATA` JSON Schema（2020-12，服务端侧约束补充说明）
- [x] ATC 全量检查：a4h 系统默认变体是 ZABAP_CLOUD_DEVELOPMENT（D11 不兼容 Cloud → 98 条全噪音），**必须显式 variant="DEFAULT"**——全量 **14 条（0 P1）**：2 P2 真缺陷已修（BAL_DB_SAVE EXCEPTIONS 清单错、排序表非键读）+ 12 P3 设计即如此（GENERATE 本体/技术串/ROLLBACK/全表读/SELECT SINGLE），已入档
- DoD：测试矩阵全绿 ✓（aUnit **97 tests / 0 alerts**）；文档与代码一致 ✓；abaplint 0 issue / 77 文件 ✓；ATC 0 P1 ✓。**新教训**：CLAS 导入必须全三元组——缺测试类的残缺导入会留下 "Missing include ...CCAU" 坏结构（force_regen 修不回，删+重建是唯一解），入档 DEV_ENVIRONMENT.md §2

### 阶段 8：系统验证（1d，需 a4h）

- [x] 播种 `ZDYN_TAB_RULES`（2026-12-15，dev client）：abap/run 直写替代 SE16N（等价），4 行——SFLIGHT 写+查、SBOOK 查+QUERY_MAX_ROW=5、`PA*` 通配、PA0008 deny
- [x] 三 FM 冒烟矩阵（2026-12-15，RFC 全链路）：writer dryrun → 531；**P 模式直写含键字段报文 → 534 + SET 只含非键列 + 自恢复校验（PRICE 430↔422.94）**；`[]` → 530、模式非法 → 501、非白名单 → 505、异 client → 536、**P 缺行 → 524 进 ET_ERRORS（deep 参数明细回流验证）**；query 全量/子集/WHERE/NO_DATA → 611、**QUERY_MAX_ROW 收口**（SBOOK count≤5）、通配放行（PA0001 过规则层→601 表不存在）、deny → 608；runner 三态 706/708/711
- [x] 中文消息抽查：T100 SPRSL='1' 共 67 行全齐，新号段 535-540/609-612/711-712 逐一确认
- [x] 冒烟抓到并修复 **PATCH 键字段入 SET 的设计缺口**（v1 全行 UPDATE 无此约束，v2 SET 直写键列非法 → 动态 SQL 解析错 528；修复 = build_set_clause 排除 it_key 字段 + 单测 set_clause_skips_key_fields）与 **小数点裸字面量非法**（build_value_literal：DEC/CURR/QUAN/FLTP 改字符串字面量由数据库转换，整数仍裸写）
- [x] 修 README：EV_DATA 的 DATS 实际输出为 ISO（'YYYY-MM-DD'，/ui2/cl_json），IV_WHERE 仍用内部格式——Schema 附录同步修正
- [x] **BAL 审计端到端验证**（2026-12-15，SLG0 用户已建）：FM 调用 → 信封 `LOG_ID`（BALOGNR）回传 ✓ → BALHDR 头（ZDYN/TOOL + 调用摘要）✓ → 消息按 LOG_HANDLE 压缩落 **BALDAT 簇表** ✓（本版本消息不在经典 BALM 表——SLG1 展示不受影响）；错误路径调用同样留痕
- [x] **GUI 手工项**（2026-12-15 全部程序化收口，记录见 DEV_ENVIRONMENT §5）：SLG0 ✅；SAAB `ZDYN_CONTROL`（API 化：组已建、三编排器 LOG-POINT 语句已启用、默认 OFF、API 开关手册）✅；STAUTHTRACE ✅（程序化等价：RFC 会话 AUTHORITY-CHECK + USOBX/USOBT 直查）；SUIM ✅（程序化等价：AGR_1251 直查，精确组 '00' 面 0、通配 58 环境既有）
- DoD：自动化冒烟矩阵全过 ✓（错误路径 + 成功路径 + 行级收集回流 + 中文翻译齐）

### 阶段 8+：部署自检（收尾增量，2026-12-15）

- [x] `ZCL_DYN_CHECK`（FINAL）：部署后一次调用出八项逐项报告——01 FM RFC 使能（TFDIR）/ 02 编排器激活态（REPOSRC）/ 03 T100 清单核对（EN 计数 = 68，`c_exp_msg_total`）/ 04 规则表播种覆盖面 / 05 SLG0 对象 / 06 检查点组 + LOG-POINT 开关态 / 07 授权自检（S_RFC + S_DEVELOP，口径同 ZCL_DYN_AUTH_SAP）/ 08 client 提示；每项独立 TRY/CATCH，单项失败不串扰；纯逻辑助手 `eval_rules`/`eval_msg_count` 公开可测（先例 RULE_DB match_rules）
- [x] 号段扩充：check 段 800-812 预留，成功号 811（`c_no_c_ok`）；MSAG 811 双语文本齐（EN 68 号 = 41+13+13+1）
- [x] FM 薄壳 `ZFM_DYN_CHECK`（RFC，无入参，EXPORTING es_result/ev_data）——**教训**：系统侧已建而本地未回吐即 diff≠0，FM 与类必须同批 serialize 入库（本次检查补齐：FM 源 + fugr.xml 登记 + SUSH ×4）
- [x] README 补 ZFM_DYN_CHECK 签名/八项报告/部署清单第 8 步，号段约定补"8 部署自检"
- DoD：abaplint 0 issue ✓；新系统上 `ZFM_DYN_CHECK` 第一次调用即冒烟本身（部署自举）

## 4. 测试矩阵

| 被测 | 替身 | 关键用例 |
|---|---|---|
| TABLE_WRITE 编排 | 全部依赖 stub | 现有 21 例迁移 + 字节上限/MANDT/仅 TRANSP/错误收集/dryrun |
| 策略 ×5（INSERT/UPDATE/DELETE/MODIFY/PATCH） | META stub | SQL 语义、subrc=4 解释、P 的 SET/转义/缺行/置空 |
| TABLE_QUERY | RULES/META/AUTH stub | 白/黑名单通配、deny 优先、清空=关闸、自引用、字段子集、QUERY_MAX_ROW、分页稳定排序 |
| ABAP_RUN | AUTH stub | 空源码/包装拒绝/三态/maxline/行号换算 |
| META_DDIC | —（纯逻辑部分） | key_where 转义、字面量构造、主键类型白名单 |
| RULE_DB | —（内存表 stub 测匹配逻辑） | CP 通配、deny 优先、自引用排除 |
| AUDIT_BAL | — | stub 断言收到的调用参数与 log_id |

## 5. 安全红线（实现时不可妥协）

1. 动态 WHERE/SET 值一律经 META 转义构造，禁止字符串直拼（AnyTabUpdateTask 的反例）；
2. 主键为空 → 报错，禁止跳过条件；
3. 错误必须同步返回（禁止更新任务静默模式进入 v2）；
4. 校验逻辑不允许出现空实现占位；
5. 全部对外文本走 `ZDYN_MSG` 常量，禁止手拼句子；
6. `LOG-POINT` 只在 SAAB 变式开启时产生载荷记录，默认 OFF。

## 6. 风险与对策

| 风险 | 对策 |
|---|---|
| FM 签名变更出错 | 阶段 6 以 sap-for-agents 系统内删建为首选路径（先系统后 git 对齐，DEV_ENVIRONMENT.md §2），abapGit 试拉校验 XML 一致性 |
| deep/typed RFC 参数兼容性 | 目标 816 已确认支持；README 记录最低系统版本要求 |
| SLG0/SAAB 是手工配置 | 部署清单显式列出，纳入上线 checklist |
| 消息号扩充与中文翻译遗漏 | `ZCL_DYN_MESSAGE` 单测遍历 T100 全号（既有模式沿用） |
| 类/FM 改名造成旧引用残留 | 删除旧对象后 abaplint `check_syntax` + 全局搜索兜底；SUSH 按新 FM 名重建 |

## 7. 里程碑

| 里程碑 | 阶段 | 累计工作量 |
|---|---|---|
| M1 骨架就绪 | 0-1 | ~1.5d |
| M2 抽象与服务可测 | 2-3 | ~3.5d |
| M3 写路径完成 | 4-5 | ~7.5d |
| M4 接口 v2 冻结 | 6 | ~8.5d |
| M5 可上线（测试+文档+系统验证） | 7-8 | ~11.5d |
