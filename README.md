# abap-dyn-io（ABAP 动态读写工具集 v2）

给 AI agent / 外部系统用的三个 RFC 能力：**按白名单动态写表**（全量错误收集）、**按白/黑名单动态查询表**（信封化错误）、**在内存里生成并执行 ABAP**（三态模式）。

SAP 侧命名与仓库对齐：包 `ZABAP-DYN-IO`、函数组 `ZAI_DYN`（S_RFC 授权范围，v2 不变）、三个 RFC 业务入口 `ZFM_DYN_TABLE_WRITE` / `ZFM_DYN_TABLE_QUERY` / `ZFM_DYN_ABAP_RUN`，另加一个部署自检入口 `ZFM_DYN_CHECK`（无入参，新系统导入后一次调用核对部署面）。abapGit 格式（`/src/` + `FOLDER_LOGIC=PREFIX`）。

> ⚠️ `ZFM_DYN_ABAP_RUN` 等价于"以 RFC 用户身份执行任意 ABAP"，唯一防线是一条 `S_DEVELOP`（OBJNAME=ZAI_DYN），请先读[已知限制与风险](#已知限制与风险)再决定它进哪个 client。
> ⚠️ `ZFM_DYN_TABLE_QUERY` 的 `IV_WHERE` 是原样进动态 WHERE 的通用查询面，只靠规则表 + `S_TABU_DIS 03` 圈面。
>
> **兼容范围**：ABAP Platform 私有部署（816 实测），动态 SQL / GENERATE SUBROUTINE POOL / AUTHORITY-CHECK 均为 on-prem 能力；**不声明 ABAP Cloud/BTP 兼容**（D11）。RFC deep 参数（表类型）在 816 已验证。

## v2 相对 v1 的关键变化

| 主题 | v1 | v2 |
|---|---|---|
| 返回协议 | `E:`/`OK:` 前缀 + `ET_RETURN` + query 的 `{"ERROR":...}` | 统一信封 `ZDYN_S_RESULT`（success/msg_no/message/count/log_id），`msg_no='000'` 表示文本型错误 |
| FM | `ZFM_DYN_TAB_QUERY` / `ZFM_ABAP_RUN_MEM` | 改名 `ZFM_DYN_TABLE_QUERY` / `ZFM_DYN_ABAP_RUN`；`TABLES` 参数全部换成 deep 类型（816） |
| 错误处理 | fail-fast（首个错误中止） | **全量收集** `ET_ERRORS`（ZDYN_T_ROW_ERROR），有错全不写 |
| P 模式 | SELECT 原行 + 合并 + UPDATE | `UPDATE SET (传入字段) WHERE (主键)` 直写（值经 META 转义构造） |
| 架构 | 单类大方法 | FINAL 编排器 + 7 个注入接口 + 5 个写策略（测试全替身，零 DDIC 依赖） |
| query 授权 | 无任何授权对象检查 | `S_TABU_DIS 03`（读）+ `QUERY_MAX_ROW` 按表收口 + 稳定排序 |
| 审计 | 无留痕 | 双通道：BAL（元数据，常开）+ ACID `ZDYN_CONTROL` 的 LOG-POINT（完整载荷，SAAB 按需开） |
| 安全 | POOL/CLUSTER 可写、跨 client 可写、无字节上限 | 仅 TRANSP 可写、异 client 拒绝（536）、IV_DATA 字节上限 10MB（535）、规则表双向自引用排除（537/610） |

## 对象清单

按功能分六组，与「架构」一节的分层一一对应。

**RFC 入口（薄壳层，签名冻结）**

| 对象 | 类型 | 说明 |
|---|---|---|
| `ZABAP-DYN-IO` | DEVC | 包 |
| `ZAI_DYN` | FUGR | 函数组，承载四个 RFC 薄壳（三业务入口 + 部署自检）；S_RFC 授权范围 |
| `ZFM_DYN_TABLE_WRITE` | FM（RFC） | 写薄壳，逻辑在 `ZCL_DYN_TABLE_WRITE` |
| `ZFM_DYN_TABLE_QUERY` | FM（RFC） | 查询薄壳（v2 改名，原 `ZFM_DYN_TAB_QUERY`） |
| `ZFM_DYN_ABAP_RUN` | FM（RFC） | 内存执行薄壳（v2 改名，原 `ZFM_ABAP_RUN_MEM`） |
| `ZFM_DYN_CHECK` | FM（RFC） | 部署自检薄壳（无入参；八项报告 = 信封 + JSON） |
| SUSH ×4 | SUSH | USOBX 记录（S_RFC 挂四个 FM） |

**编排器（FINAL，流程与提交决策）**

| 对象 | 类型 | 说明 |
|---|---|---|
| `ZCL_DYN_TABLE_WRITE` | CLAS | 写编排器（入参校验→准入→解析→全量校验→策略→提交决策） |
| `ZCL_DYN_TABLE_QUERY` | CLAS | 查询编排器（六步流水 + 609 授权 + QUERY_MAX_ROW + 稳定排序） |
| `ZCL_DYN_ABAP_RUN` | CLAS | 内存执行编排器（wrap/limit/syntax/generate/execute 步骤化） |

**写策略与行装配**

| 对象 | 类型 | 说明 |
|---|---|---|
| `ZCL_DYN_INSERT/_UPDATE/_DELETE/_MODIFY/_PATCH` | CLAS | 5 个写策略（CASE 工厂创建，PATCH 走 SET 直写） |
| `ZCL_DYN_ROW_BINDER` | CLAS | 行集合→行/内表共享装配（ASSIGN+转换+MANDT 兜底+518/519 收集，静态工具类，策略 ×5 共用） |

**注入接口（依赖倒置，aUnit 替身的缝）**

| 对象 | 类型 | 说明 |
|---|---|---|
| `ZIF_DYN_*` ×7 | INTF | `MSG_NO`（号段常量）/ `ROW_SOURCE`（行集合类型权威定义）/ `TABLE_META` / `RULE_SOURCE` / `AUTHORITY` / `AUDIT` / `WRITE_MODE` |

**领域服务（SAP 实现，经接口注入）**

| 对象 | 类型 | 说明 |
|---|---|---|
| `ZCL_DYN_JSON_ROWS` | CLAS | `IV_DATA` 的 JSON 解析（实现 `ZIF_DYN_ROW_SOURCE`，parse 可重入） |
| `ZCL_DYN_META_DDIC` | CLAS | DD02L/DD03L/RTTI 封装 + `build_key_where`/`build_literal`（转义红线） |
| `ZCL_DYN_RULE_DB` | CLAS | `ZDYN_TAB_RULES` 读取 + 匹配（CP 通配/deny 优先/自引用排除） |
| `ZCL_DYN_AUTH_SAP` | CLAS | S_TABU_DIS 02/03 + S_DEVELOP |
| `ZCL_DYN_AUDIT_BAL` | CLAS | BAL 审计（ZDYN/TOOL），返回 BALOGNR |
| `ZCL_DYN_MESSAGE` | CLAS | T100 渲染出口（无前缀协议） |
| `ZCL_DYN_CHECK` | CLAS | 部署自检（八项报告，`run` 逐项 + `run_full` 信封+JSON） |

**DDIC 契约（信封 / 错误收集 / 规则表 / 消息）**

| 对象 | 类型 | 说明 |
|---|---|---|
| `ZDYN_S_RESULT` | INTTAB | 信封：success / msg_no / message / count / log_id |
| `ZDYN_S_ROW_ERROR`+`ZDYN_T_ROW_ERROR` | INTTAB/TTYP | 行级错误收集（row / msg_no / message） |
| `ZDYN_S_FIELD_META`+`ZDYN_T_FIELD_META` | INTTAB/TTYP | query 字段元数据出参 |
| `ZDYN_T_FIELDNAME` | TTYP | query 字段子集入参 |
| `ZDYN_TAB_RULES` | TABL | 访问规则表（写白名单 + 查询白/黑名单 + MAX_ROW + QUERY_MAX_ROW），TOBJ 随包 |
| `ZDYN_MSG` | MSAG | 消息类（主语言英文 + 中文翻译）：writer 500-540、query 600-612、runner 700-712、check 811（共 68 号） |
| `ZDYN_CONTROL` | ACID | LOG-POINT 检查点组（随包，三编排器 LOG-POINT 编译期依赖；默认 OFF） |

约定：**逻辑全部在类里，FM 只是薄壳**。FM 签名冻结，改行为请改类。

## 架构

```
RFC 薄壳（签名 v2，冻结）          编排器（FINAL，create() 注入工厂）      领域服务（接口 + SAP 实现）
ZFM_DYN_TABLE_WRITE ──► ZCL_DYN_TABLE_WRITE ─┬─ ZIF_DYN_ROW_SOURCE  ◄══ ZCL_DYN_JSON_ROWS
                                             ├─ ZIF_DYN_TABLE_META  ◄══ ZCL_DYN_META_DDIC
                                             ├─ ZIF_DYN_RULE_SOURCE ◄══ ZCL_DYN_RULE_DB
                                             ├─ ZIF_DYN_AUTHORITY   ◄══ ZCL_DYN_AUTH_SAP
                                             ├─ ZIF_DYN_AUDIT       ◄══ ZCL_DYN_AUDIT_BAL
                                             └─ CASE ─► ZCL_DYN_INSERT/_UPDATE/_DELETE/_MODIFY/_PATCH
                                                        （实现 ZIF_DYN_WRITE_MODE，行装配共用
                                                        ZCL_DYN_ROW_BINDER）
ZFM_DYN_TABLE_QUERY ──► ZCL_DYN_TABLE_QUERY（六步：准入→授权→结构→列解析→SELECT→JSON）
ZFM_DYN_ABAP_RUN   ──► ZCL_DYN_ABAP_RUN（wrap→limit→syntax→generate→execute）
ZFM_DYN_CHECK      ──► ZCL_DYN_CHECK（部署自检：八项逐项报告，run→run_full）

共用：ZIF_DYN_MSG_NO（号段常量）、ZCL_DYN_MESSAGE（无前缀渲染 + 信封失败出口）、
      ZCL_DYN_ROW_BINDER（行装配）、BAL 审计（常开）+ ACID ZDYN_CONTROL LOG-POINT（SAAB 按需开）
```

![abap-dyn-io v2 架构总览](docs/architecture/zdyn-tool-architecture.png)

> 图源文件：[docs/architecture/zdyn-tool-architecture.excalidraw](docs/architecture/zdyn-tool-architecture.excalidraw)（可在 Excalidraw 中继续编辑）

## 快速开始

```abap
" 1) 只解析不写库，验证报文格式（dryrun）
CALL FUNCTION 'ZFM_DYN_TABLE_WRITE'
  EXPORTING iv_table = 'ZTEST_DEMO'
            iv_mode  = 'M'
            iv_data  = `[{"ID":"001","NAME":"Alice"},{"ID":"002","NAME":"Bob"}]`
            iv_dryrun = 'X'
  IMPORTING es_result = DATA(ls_result)
            et_errors = DATA(lt_errors).

" 2) P 模式直写：只改传入的字段，其余保持库中原值；值给 "" 表示明确置空
CALL FUNCTION 'ZFM_DYN_TABLE_WRITE'
  EXPORTING iv_table = 'ZTEST_DEMO'
            iv_mode  = 'P'
            iv_data  = `[{"ID":"001","AMOUNT":"300.00"},{"ID":"002","NAME":""}]`
  IMPORTING es_result = ls_result
            et_errors = lt_errors.

" 3) 查表：字段子集 + WHERE 片段 + 分页，结果是大写键的 JSON 数组
CALL FUNCTION 'ZFM_DYN_TABLE_QUERY'
  EXPORTING iv_table    = 'SFLIGHT'
            iv_rowcount = 20
            iv_where    = `CARRID = 'AA'`
            it_fieldnames = VALUE #( ( fieldname = 'CARRID' ) ( fieldname = 'FLDATE' ) )
  IMPORTING es_result = ls_result
            ev_data   = DATA(lv_json)
            et_fields = DATA(lt_fields).

" 4) 内存里跑一段 ABAP，结果从 ev_out 带回来（IV_RUNMODE：RUN/GEN/CHK）
CALL FUNCTION 'ZFM_DYN_ABAP_RUN'
  EXPORTING iv_source = `DATA lv_n TYPE i.\nDO 5 TIMES.\nlv_n = lv_n + sy-index.\nENDDO.\ncv_out = |sum={ lv_n }|.`
  IMPORTING es_result = ls_result
            ev_prog   = DATA(lv_prog)
            ev_out    = DATA(lv_out).
```

判断成败看 `ES_RESULT-SUCCESS`；失败时 `MSG_NO` + `MESSAGE` 给出号与文本，行级明细在 `ET_ERRORS`。

## ZFM_DYN_TABLE_WRITE

### 签名（v2，冻结）

| 参数 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `IV_TABLE` | TABNAME | — | 目标表名，大小写不敏感 |
| `IV_MODE` | CHAR1 | `'M'` | `M` / `I` / `U` / `D` / `P` |
| `IV_DATA` | STRING | — | 行集合 JSON，见下与 JSON Schema |
| `IV_COMMIT` | ABAP_BOOLEAN | `'X'` | 成功时 `COMMIT WORK AND WAIT` |
| `IV_DRYRUN` | ABAP_BOOLEAN | `' '` | `'X'` = 走完校验不执行策略（不读库，不校验目标行存在） |
| `ES_RESULT` | ZDYN_S_RESULT | | 信封 |
| `ET_ERRORS` | ZDYN_T_ROW_ERROR | | 行级错误全量收集（deep 参数，816+） |

### IV_DATA 格式与转换

```json
[
  {"ID": "001", "NAME": "Alice", "AMOUNT": "100.00"},
  {"ID": "002", "NAME": "Bob",   "AMOUNT": "100.00"}
]
```

- 顶层是行对象数组或单个行对象；字段名不分大小写（统一转大写）；`[]` → 消息 530。
- 值必须是标量：字符串原样（转义已解码，可含 `;`、`=`、换行）；数字按字面量（`1.50`、`1e3`、超长整数不丢精度）；`true`→`X`；`false`/`null`→空。
- 拒绝（行级错误进 `ET_ERRORS`）：嵌套对象/数组（515）、同行重复字段含大小写差异（516）、空键（517）、非对象元素（513）、空行对象（514）、顶层标量（511）、旧 `NAME=VALUE;` 格式（512）、JSON 语法错（510）。
- 值到字段的转换 = ABAP 赋值转换：整数列收 `1.5` 四舍五入不报错；`NUMC` 收 `1.5` 变垃圾值不报错；`DATS`/`TIMS` 只认内部格式 `YYYYMMDD`/`HHMMSS`；字符类超长静默截断。机器可读契约见 [JSON Schema](#附录-b-json-schema)。
- `IV_DATA` 字节上限 10MB（UTF-8 字节数，超限 535）。

### IV_MODE 语义

| 模式 | 实际语句 | 语义 | 主键为空 |
|---|---|---|---|
| `M` | `MODIFY` | upsert：存在则整行更新，不存在则插入 | 报错 520 |
| `I` | `INSERT ... ACCEPTING DUPLICATE KEYS` | 插入，重复键静默跳过（subrc 恒 0） | 允许 |
| `U` | `UPDATE` | 整行更新，目标行不存在则跳过（subrc=4 → 533） | 报错 520 |
| `D` | `DELETE` | 按行主键删除，只需给主键字段（subrc=4 → 533） | 报错 520 |
| `P` | `UPDATE SET (传入字段) WHERE (主键)` | 只改传入的字段，其余保持库中原值 | 报错 520 |

**整行语义警告**：`M`/`I`/`U`/`D` 没传的字段按初始值写入，会把库里原值清掉。要保留原值请用 `P`。
**P 模式 SET 说明**：SET 值一律经 `ZCL_DYN_META_DDIC` 构造——字符类加引号并转义单引号（`a'b` → `'a''b'`），数值白名单（INT1-8/DEC/CURR/QUAN/FLTP）裸写，白名单外（RAW/STRG 等）行错误 539；空串 → `''`（明确置空）。目标行不存在 → 行错误 524 进 `ET_ERRORS`，其余行照写；编排器见错误统一回滚（有错全不写）。并发语义 last-write-wins，大批量不要用 `P`。

### 准入与权限

1. 规则表：存在（505）+ `WRITE_ALLOW='X'`（506）+ 未过期（507）；`MAX_ROW` 行数上限只降不升（509）。写规则表自身 → 537 硬拒绝。
2. `S_TABU_DIS`：`ACTVT=02` + 目标表 `DICBERCLS`（508）。
3. 仅 `TRANSP` 可写（504）；异 client 硬拒绝（536）；主键为空（520）。

### 错误返回

不抛异常，成败看 `ES_RESULT-SUCCESS`；号段 500-540（段内按流程排列：入参与准入 → 解析与行校验 → 策略执行兜底 → 成功态 → 上限红线与共用号）。通道列：**信封** = `SUCCESS` 置空、错误在 `ES_RESULT`；**行级** = 进 `ET_ERRORS`（其余行照常校验，有错全不写）；**成功** = `SUCCESS`='X'。

| 号 | 通道 | 含义 |
|---|---|---|
| 500 | 信封 | IV_TABLE 为空 |
| 501 | 信封 | IV_MODE 非法（M/I/U/D/P 之外） |
| 502 | 信封 | IV_DATA 为空 |
| 503 | 信封 | 表不存在或未激活 |
| 504 | 信封 | 非 TRANSP 不可写（回填 tabclass） |
| 505 | 信封 | 规则表无该表维护行 |
| 506 | 信封 | 规则关闭（WRITE_ALLOW 空） |
| 507 | 信封 | 规则已过期（VALID_UNTIL） |
| 508 | 信封 | 无 S_TABU_DIS 02 授权（表授权组） |
| 509 | 信封 | 超过规则表 MAX_ROW 上限 |
| 510 | 行级 | JSON 语法错（同时进信封，msg_no='000'） |
| 511 | 行级 | 顶层不是行对象/行对象数组 |
| 512 | 行级 | 旧 `NAME=VALUE;` 文本格式已停用 |
| 513 | 行级 | 行元素不是 JSON 对象 |
| 514 | 行级 | 空行对象（无任何字段） |
| 515 | 行级 | 值不是标量（嵌套对象/数组） |
| 516 | 行级 | 同行重复字段（含大小写差异） |
| 517 | 行级 | 空字段名 |
| 518 | 行级 | 字段不属于目标表 |
| 519 | 行级 | 值被目标字段类型拒绝 |
| 520 | 行级 | 主键字段为空 |
| 521 | 行级 | 表无主键字段，P 模式不可用 |
| 522 | 行级 | 行工作区 ASSIGN 失败 |
| 523 | 行级 | PATCH 前置 SELECT 失败 |
| 524 | 行级 | PATCH 目标行不存在 |
| 525 | 行级 | PATCH UPDATE 失败 |
| 526 | 行级 | PATCH UPDATE subrc 非零 |
| 527 | 信封 | 写入失败已回滚（sy-subrc 非零） |
| 528 | 信封 | 写入路径运行期错误 |
| 529 | 信封 | 行类型构造失败（表类型绑定） |
| 530 | 信封 | 无有效数据行（如 `[]`） |
| 531 | 成功 | dryrun：解析 N 行，未写库 |
| 532 | 成功 | 保留（v1 P 模式兼容号） |
| 533 | 成功 | 部分行被跳过/未命中 |
| 534 | 成功 | 全部行处理完成 |
| 535 | 信封 | IV_DATA 超字节上限（10MB） |
| 536 | 行级 | 异 client 写入硬拒绝 |
| 537 | 信封 | 规则表自身写入硬拒绝 |
| 538 | 成功 | 工具调用已留痕（BAL 审计，三入口共用） |
| 539 | 行级 | 动态 WHERE/SET 字面量类型不支持 |
| 540 | 行级 | 主键字段不在行工作区 |

## ZFM_DYN_TABLE_QUERY

与 `RFC_READ_TABLE` 同形的通用查询：表名 + 字段子集 + 自由 WHERE 片段 + 分页，结果 JSON（大写键）。

### 签名（v2，冻结）

| 参数 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `IV_TABLE` | TABNAME | — | 表名，大小写不敏感 |
| `IV_NO_DATA` | ABAP_BOOLEAN | `' '` | `'X'` = 只回 `ET_FIELDS` 元数据，`EV_DATA` 返回 `[]` |
| `IV_ROWSKIPS` | I | `0` | 跳过行数（OFFSET），负数按 0 |
| `IV_ROWCOUNT` | I | `0` | 最多返回行数，`0` = 100000，再与 `QUERY_MAX_ROW` 取小 |
| `IV_WHERE` | STRING | — | 原样进动态 WHERE 的单个 SQL 片段（替代 v1 OPTIONS 多行拼接）；不做语法/语义过滤 |
| `IT_FIELDNAMES` | ZDYN_T_FIELDNAME | — | 字段子集（空 = 全量），deep 参数 |
| `ES_RESULT` | ZDYN_S_RESULT | | 信封（count = 返回行数） |
| `EV_DATA` | STRING | | 成功 = 行对象 JSON 数组（大写键，压缩）；失败 = 空 |
| `ET_FIELDS` | ZDYN_T_FIELD_META | | 字段元数据（fieldname/key/inttype/length/fieldtext），`NO_DATA` 也回填 |

### 行为要点

- **准入**：规则白/黑名单（607/608/610，通配 `PA*`、deny 优先、清空=关闸）→ `S_TABU_DIS 03`（609）→ 表存在（601）。
- **仅 TRANSP + VIEW 可查**（612）；`IV_WHERE` 语法错 → 604。
- **QUERY_MAX_ROW**（规则表新增列）：按表收口只降不升。
- **分页稳定排序**（D9）：全量列 `ORDER BY PRIMARY KEY`；列子集 `ORDER BY 主键列+所选列`（去重保序）。
- 字段子集字段必须存在（602）；`ET_FIELDS` 元数据取自原表 DDIC。
- 只做表级准入，不做行级授权（`S_TABU_LIN`）；能调 FM 即可读白名单表全部列、全部 client。

### 错误返回

| 号 | 通道 | 含义 |
|---|---|---|
| 600 | 信封 | 表名空 |
| 601 | 信封 | 表不存在或未激活 |
| 602 | 信封 | 字段不属于表 |
| 603 | 信封 | 字段子集结构构造失败 |
| 604 | 信封 | SELECT 失败（含 WHERE 语法错） |
| 605 | 信封 | 表结构解析失败（RTTI） |
| 606 | 信封 | 字段固定值不完全（降级沿用实例值） |
| 607 | 信封 | 不在查询白名单（QUERY_ALLOW） |
| 608 | 信封 | 命中查询黑名单（QUERY_DENY，优先） |
| 609 | 信封 | 无 S_TABU_DIS 03 授权 |
| 610 | 信封 | 查询规则表自身被拒绝 |
| 611 | 成功 | 查询执行完成（N 行） |
| 612 | 信封 | 仅 TRANSP/VIEW 可查（回填 tabclass） |

## ZFM_DYN_ABAP_RUN

在内存里生成并执行一段 ABAP（`GENERATE SUBROUTINE POOL`），不落仓库对象。

### 签名（v2，冻结）

| 参数 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `IV_SOURCE` | STRING | — | 只写方法体语句（不要 `PROGRAM.`/`FORM`/`ENDFORM.`），结果赋值给 `cv_out` |
| `IV_RUNMODE` | CHAR3 | `'RUN'` | `RUN` 执行 / `GEN` 只生成 / `CHK` 仅语法检查（不占临时池名额）；非法值 712 |
| `IV_MAXLINE` | I | `500` | 源码行数上限（含空行），超限 704 |
| `ES_RESULT` | ZDYN_S_RESULT | | count = 调用方源码行数 |
| `EV_PROG` | PROGNAME | | 临时池名（`%_T...`，CHK 为空） |
| `EV_OUT` | STRING | | `cv_out` 的值；运行期出错保留出错前已赋的值 |

- 语法错误行号已换算回调用方行号（705）。授权：`S_DEVELOP`（OBJNAME=ZAI_DYN，ACTVT=01）→ 701。
- 只能兜住基于类的异常（710 取 `previous`）；`ASSERT` 失败、`MESSAGE A/X`、内核错误仍 dump。
- 临时子程序池不主动删除，同一内部会话反复调用会累积占内存；无执行超时保护，死循环会挂住工作进程。

### 错误返回

| 号 | 通道 | 含义 |
|---|---|---|
| 700 | 信封 | IV_SOURCE 为空 |
| 701 | 信封 | 无 S_DEVELOP 授权（OBJNAME=ZAI_DYN） |
| 702 | 信封 | 源码含 PROGRAM/REPORT/FORM 包装语句 |
| 703 | 信封 | 无任何语句 |
| 704 | 信封 | 超过 IV_MAXLINE 行数上限 |
| 705 | 信封 | 语法错误（行号已换算回调用方） |
| 706 | 成功 | CHK 通过（N 行，未生成） |
| 707 | 信封 | GENERATE 失败（sy-subrc/行/词） |
| 708 | 成功 | GEN 完成（N 行编入池名，未执行） |
| 709 | 信封 | 临时池丢失或 PERFORM 失败 |
| 710 | 信封 | 运行期错误（`EV_OUT` 保留出错前已赋的值） |
| 711 | 成功 | 执行完成（N 行，池名在 `EV_PROG`） |
| 712 | 信封 | IV_RUNMODE 非法 |

## ZFM_DYN_CHECK

部署自检：新系统导入 + 配置完成后一次调用，返回八项逐项报告（无入参；JSON 明细在 `EV_DATA`，信封 `MSG_NO=811`）。

### 签名（v2，冻结）

| 参数 | 类型 | 说明 |
|---|---|---|
| `ES_RESULT` | ZDYN_S_RESULT | 信封（count = 报告项数，成功号 811） |
| `EV_DATA` | STRING | 报告 JSON 数组（check/status/detail） |

### 八项报告

| # | 检查项 | 失败/降级含义 |
|---|---|---|
| 01 | 三个业务 FM 的 RFC 使能态（TFDIR-FMODE=R） | F：FM 缺失或未 RFC 使能 |
| 02 | 三个编排器类激活态（REPOSRC R3STATE=A） | F：类未激活（导入不完整） |
| 03 | `ZDYN_MSG` T100（EN）计数 = 68 | F：消息 XML 与号段常量漂移 |
| 04 | 规则表播种覆盖面（当前 client：总行/写放行/查放行） | W：空表或全关（按设计关闸，提醒播种） |
| 05 | SLG0 日志对象 `ZDYN`/`TOOL` 已建 | W：BAL 审计静默降级（log_id 空） |
| 06 | 检查点组 `ZDYN_CONTROL` 存在 + LOG-POINT 开关态 | F：编译期依赖未满足 |
| 07 | 授权自检（当前 RFC 用户：S_RFC + S_DEVELOP） | F/W：S_RFC 缺 → F；仅 S_DEVELOP 缺 → W（生产 client 预期） |
| 08 | client 策略提示（runner 仅 dev/test client） | O：提示性 |

status 取值：`O` = 通过 / `W` = 提醒（不阻断）/ `F` = 失败。每项独立 TRY/CATCH，单项内部错误不影响其余项。新系统上第一次调用即冒烟本身。

## 访问规则表 `ZDYN_TAB_RULES`

writer 和 query 共用，键 `MANDT + TABNAME`（按 client 隔离）。

| 字段 | 类型 | 说明 |
|---|---|---|
| `TABNAME` | CHAR(30) | 目标表名，填大写；query 侧支持 `CP` 通配（`PA*`） |
| `WRITE_ALLOW` | CHAR(1) | writer 白名单：`'X'` 才放行 |
| `QUERY_ALLOW` | CHAR(1) | query 白名单：`'X'` 放行；无任何启用行 = 全拒（清空=关闸） |
| `QUERY_DENY` | CHAR(1) | query 黑名单：`'X'` 拒绝，优先于白名单 |
| `MAX_ROW` | INT4 | writer 单次行数上限；`0` = 默认 10000，只降不升 |
| `QUERY_MAX_ROW` | INT4 | query 单次行数上限（精确键行生效）；`0` = 默认 100000，只降不升 |
| `VALID_UNTIL` | DATS | writer 过期日，空 = 长期；过期即拒（507） |
| `CHANGED_BY`/`CHANGED_ON`/`REMARK` | | 备注用，工具不自动填 |

典型配法：`ZTABL00001` 可写可查；`SFLIGHT` 只读；`PA*` 整族可查 + `PA0008` 单独禁掉。

## 审计与留痕（双通道）

1. **BAL（元数据，常开）**：编排器入口 `log_call` → SLG1 可查（对象 `ZDYN`/子对象 `TOOL`，extnumber=调用摘要，消息 538），`LOG_ID`（BALOGNR）经信封回传关联。SLG0 未建时优雅降级（log_id 空，不阻断业务）。
2. **LOG-POINT（完整载荷，按需开）**：检查点组 `ZDYN_CONTROL`（一个组，三个入口用 `SUBKEY 'WRITE'/'QUERY'/'RUN'` 区分，LOG-POINT 语句已启用——**编译期依赖组存在，部署新系统须先建组**）。**默认 OFF**（组 `DEF_MODE=0`），需要留痕时经 API 开：`CL_AAB_OBJECT_FACTORY` → `get_checkpoint_group( 'ZDYN_CONTROL' )` → `set_activation_mode( logpoint = 'X' )` → `activate( sync_imode = 'X' )`，用完 `delete_log( )` + `deactivate( sync_imode = 'X' )`；或 SAAB GUI 等价操作（`sync_imode` 必传，否则只写 DB、在用会话看不到）。

## 部署清单（v2）

1. **导入**：abapGit 拉取本仓库即可，`.abapgit.xml` 已配好 `/src/` + `PREFIX`；根目录 `README.md` 会被映射为 README 对象。
2. **规则表** `ZDYN_TAB_RULES`：TOBJ 维护对象随包传输，SE54 生成 SM30 维护对话框（一次性手工步骤），或用 SE16N 维护。按 client 播种；query 无任何 `QUERY_ALLOW` 行时拒绝一切查询。
3. **授权**：
   - `S_RFC`：`RFC_TYPE=FUGR`，`RFC_NAME=ZAI_DYN`（函数组不变）。USOBX 挂 FM 名、实际校验用函数组名，建议 STAUTHTRACE 实测一次。
   - `S_DEVELOP`（runner 用）：`OBJNAME=ZAI_DYN`（v2 新值），`ACTVT=01`。
   - `S_TABU_DIS` 读写分开：writer `ACTVT=02`、query `ACTVT=03`，按目标表 `DICBERCLS`。
4. **BAL 审计**：SLG0 建日志对象 `ZDYN` + 子对象 `TOOL`（手工步骤）；SLG2 定期清理 job。未建时优雅降级。
5. **LOG-POINT**：检查点组 `ZDYN_CONTROL` 随包传输（`zdyn_control.acid.xml`，abapGit 含 ACID 序列化器；导入后组即存在、默认 OFF）。按需经 API 激活（见「审计与留痕」）。
6. **专用 RFC 服务用户**：最小授权集 `S_RFC` + `S_TABU_DIS`（02/03 按需）；runner 仅 dev client 附加 `S_DEVELOP`。
7. **client 选择**：`ZFM_DYN_ABAP_RUN` 建议只在开发/测试 client 启用。
8. **部署自检**：以上步骤完成后调用 `ZFM_DYN_CHECK`（无入参），八项报告一次核对 FM 使能/类激活/T100 清单/规则播种/SLG0/检查点组/授权/client 提示；任何 `F` 项先处理后上线。

## 已知限制与风险

| # | 问题 | v2 状态 |
|---|---|---|
| 1 | 内存执行任意 ABAP = 远程代码执行，唯一防线是一条 S_DEVELOP | **固有风险**：靠授权 + client 隔离 + 审计（不可用语句黑名单——嵌套 GENERATE 可绕过，是安全剧场） |
| 2 | 有了 runner，writer/query 的全部防护可被绕过 | **固有风险**：三个工具要一起评估 |
| 3 | 错误路径无条件 ROLLBACK，会回滚调用方未提交的 LUW | **保留**（设计取舍） |
| 4 | 整行写（M/I/U/D）静默清空未传字段 | **保留**（文档警告 + P 模式替代） |
| 5 | 字符字段超长静默截断（数值类型报错） | **保留**（ABAP 赋值转换语义） |
| 6 | query 不查 S_TABU_LIN（行级授权） | **保留**（文档说明） |
| 7 | 值到字段无类型级校验（NUMC/DATS 静默垃圾值） | **保留**（JSON Schema 提示调用方） |
| 8 | 临时池不清理、无执行超时 | **保留** |
| 9 | 审计 LOG-POINT 载荷需启用 | **已收口**（检查点组已建、语句已启用，默认 OFF，API 按需开） |
| 10 | 大报文内存占用约原文两倍 | **缓解**：10MB 字节上限（535） |
| ~~11~~ | ~~POOL/CLUSTER 可写~~ | **v2 已修**：504 仅 TRANSP |
| ~~12~~ | ~~跨 client 写入~~ | **v2 已修**：536 硬拒绝 |
| ~~13~~ | ~~query 无授权检查~~ | **v2 已修**：609 S_TABU_DIS 03 |
| ~~14~~ | ~~无留痕~~ | **v2 已修**：BAL 常开 + LOG-POINT 按需 |
| ~~15~~ | ~~规则表可自引用扩权~~ | **v2 已修**：537/610 双向排除 |
| ~~16~~ | ~~P 模式读-合并-写慢且丢并发更新~~ | **v2 已修**：SET 直写 |

## 附录 A：pyrfc（Python）调用示例

```python
import json
import pyrfc

conn = pyrfc.Connection(
    ashost="your-host", sysnr="00", client="001",
    user="RFC_AGENT", passwd="***",
)

# 1) 写表（M 模式 + dryrun 预检）
result = conn.call(
    "ZFM_DYN_TABLE_WRITE",
    IV_TABLE="ZTABL00001",
    IV_MODE="M",
    IV_DATA=json.dumps([
        {"ID": "001", "NAME": "Alice", "AMOUNT": "100.00"},
        {"ID": "002", "NAME": "Bob",   "AMOUNT": "200.00"},
    ]),
    IV_COMMIT="X",
    IV_DRYRUN="",
)
print(result["ES_RESULT"]["SUCCESS"], result["ES_RESULT"]["MSG_NO"])   # X 534
for row in result["ET_ERRORS"]:
    print(row["ROW"], row["MSG_NO"], row["MESSAGE"])

# 2) P 模式直写（只改传入字段；"" 表示明确置空）
result = conn.call(
    "ZFM_DYN_TABLE_WRITE",
    IV_TABLE="ZTABL00001", IV_MODE="P",
    IV_DATA=json.dumps([{"ID": "001", "AMOUNT": "300.00"}, {"ID": "002", "NAME": ""}]),
)
print(result["ES_RESULT"]["MESSAGE"])

# 3) 查询（字段子集 + WHERE + 分页，结果 JSON）
result = conn.call(
    "ZFM_DYN_TABLE_QUERY",
    IV_TABLE="SFLIGHT",
    IV_ROWCOUNT=20,
    IV_WHERE="CARRID = 'AA' AND FLDATE >= '20260101'",
    IT_FIELDNAMES=[{"FIELDNAME": "CARRID"}, {"FIELDNAME": "FLDATE"}],
)
rows = json.loads(result["EV_DATA"])
meta = result["ET_FIELDS"]      # [{'FIELDNAME': 'CARRID', 'KEY': 'X', ...}]

# 4) 只看结构（NO_DATA）
result = conn.call("ZFM_DYN_TABLE_QUERY", IV_TABLE="SFLIGHT", IV_NO_DATA="X")
print(result["ET_FIELDS"])

# 5) 内存执行 ABAP（RUN/GEN/CHK）
result = conn.call(
    "ZFM_DYN_ABAP_RUN",
    IV_SOURCE="DATA lv_n TYPE i.\nDO 5 TIMES.\nlv_n = lv_n + sy-index.\nENDDO.\ncv_out = |sum={ lv_n }|.",
    IV_RUNMODE="RUN",
)
print(result["EV_OUT"], result["EV_PROG"], result["ES_RESULT"]["MSG_NO"])   # sum=15 %_T... 711
```

注意：RFC 返回的信封字段是字符型（`SUCCESS`='X'/空、`MSG_NO`='534'、`COUNT`='1'）；`IT_FIELDNAMES` 是 deep 表参数，pyrfc 以 dict 列表传入；agent 判断成败一律看 `SUCCESS` + `MSG_NO`。

## 附录 B：JSON Schema

### IV_DATA（`ZFM_DYN_TABLE_WRITE`）

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "title": "abap-dyn-io IV_DATA (row set)",
  "oneOf": [
    { "type": "array", "items": { "$ref": "#/$defs/row" } },
    { "$ref": "#/$defs/row" }
  ],
  "$defs": {
    "row": {
      "type": "object",
      "minProperties": 1,
      "propertyNames": { "pattern": "^[A-Za-z0-9_/]+$" },
      "additionalProperties": { "type": ["string", "boolean", "null"] }
    }
  }
}
```

约束补充（Schema 无法表达的，超限即被服务端拒绝）：字段名必须存在于目标表（大小写不敏感，518）；同一行内字段名大小写不敏感去重（516）；值必须是标量（515 拒绝嵌套）；布尔按 `true→X / false/null→空` 落字段；数字按字面量交给目标字段；空数组 `[]` → 530；行数与字节上限见上。字段名清单与类型用 `ZFM_DYN_TABLE_QUERY` 的 `NO_DATA` 模式获取。

### EV_DATA（`ZFM_DYN_TABLE_QUERY`）

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "title": "abap-dyn-io EV_DATA (query result rows)",
  "type": "array",
  "items": { "type": "object" }
}
```

行对象的键 = 所选字段名大写原样；值的 JSON 型别随 DDIC（`/ui2/cl_json` 序列化）：`i/INT4` → number，`DATS` → `'YYYY-MM-DD'`（ISO，a4h 实测）、`TIMS` → `'HH:MM:SS'`，`CHAR/NUMC` → string，`DEC/CURR/QUAN` → number，字符串原样（含换行）。注意：`IV_WHERE` 里的 DATS/TIMS 比较值仍要用**内部格式**（`FLDATE = '20161115'`）。精确型别以 `ET_FIELDS` 为准。失败时 `EV_DATA` 为空，错误在 `ES_RESULT`。

## 开发约定

- **改行为改类**（`ZCL_*` 编排器/策略/服务），不要往 FM 壳里加逻辑。
- **FM 签名冻结**：加参数必须删除重建；RFC 参数全 `VALUE()`，签名不接受 `TYPE c LENGTH n`（用 DDIC 元素如 char3）。
- **不要随手改 runner 的 `OBJNAME`（现值 `ZAI_DYN`）**，否则已授出的权限全部失效。
- 动态 WHERE/SET 值一律经 `ZCL_DYN_META_DDIC` 的 `build_key_where`/`build_literal`（转义红线），禁止字符串直拼；主键为空报错，禁止跳过条件。
- **错误文本走消息类 `ZDYN_MSG`**，号经 `zif_dyn_msg_no=>c_*` 常量，代码里禁裸数字与手拼句子。号段约定：**百位段按工具分**（5 写 / 6 查 / 7 跑 / 8 部署自检），`'000'` 保留为无号文本错误（原话在 message），538-540 为三入口共用号（审计/字面量/键绑定）；完整清单见四个 FM 的「错误返回」表。新号在所属段内顺延（改号要 XML 与常量两边同改，跑 `ZCL_DYN_MESSAGE` 单测遍历 T100）。
- 集成测试：aUnit 走接口替身（零 DDIC 依赖），SQL 落库行为由系统冒烟覆盖。
- 本地静态检查：仓库根目录 `abaplint`（0 issue 基线）；编译级复核用 ADT syntax（abaplint check_syntax 非全类型检查）。

## 目录结构

```
.abapgit.xml                                   abapGit 配置（包 ZABAP-DYN-IO，/src/ + PREFIX）
abaplint.json                                  abaplint 规则
README.md                                      本文件
docs/DEVELOPMENT_PLAN.md                       v2 开发计划（唯一执行基线）
docs/DEV_ENVIRONMENT.md                        开发环境与同步工作流
.github/workflows/abaplint.yml                 GitHub Actions abaplint CI
docs/architecture/                            架构图（zdyn-tool-architecture.excalidraw / .png）
src/
  package.devc.xml                             包描述
  zai_dyn.fugr.xml                             函数组 + 四个 FM 签名（v2，REMOTE_CALL=R）
  zai_dyn.fugr.saplzai_dyn.abap/.xml           函数组主程序
  zai_dyn.fugr.lzai_dyntop.abap/.xml           全局声明
  zai_dyn.fugr.zfm_dyn_table_write.abap        写薄壳
  zai_dyn.fugr.zfm_dyn_table_query.abap        查询薄壳（v2 改名）
  zai_dyn.fugr.zfm_dyn_abap_run.abap           内存执行薄壳（v2 改名）
  zai_dyn.fugr.zfm_dyn_check.abap              部署自检薄壳（八项报告）
  zif_dyn_msg_no.intf.abap/.xml                号段常量（500-540/600-612/700-712/811）
  zif_dyn_row_source.intf.abap/.xml            行集合类型权威定义 + parse
  zif_dyn_table_meta / rule_source / authority / audit / write_mode .intf.*
  zcl_dyn_table_write.clas.*                   写编排器
  zcl_dyn_table_query.clas.*                   查询编排器
  zcl_dyn_abap_run.clas.*                      内存执行编排器
  zcl_dyn_insert/_update/_delete/_modify/_patch.clas.*   写策略 ×5
  zcl_dyn_row_binder.clas.*                    行集合→行/内表共享装配（策略 ×5 共用）
  zcl_dyn_json_rows.clas.*                     IV_DATA 解析（实现 ZIF_DYN_ROW_SOURCE）
  zcl_dyn_meta_ddic.clas.*                     DDIC 元数据 + 动态字面量构造（转义红线）
  zcl_dyn_rule_db.clas.*                       规则表读取与匹配
  zcl_dyn_auth_sap.clas.*                      授权检查
  zcl_dyn_audit_bal.clas.*                     BAL 审计
  zcl_dyn_message.clas.*                       T100 渲染出口（无前缀）
  zcl_dyn_check.clas.*                         部署自检（八项报告）
  zdyn_s_result.tabl.xml                       信封结构
  zdyn_s_row_error.tabl.xml / zdyn_t_row_error.ttyp.xml   行错误收集
  zdyn_s_field_meta.tabl.xml / zdyn_t_field_meta.ttyp.xml / zdyn_t_fieldname.ttyp.xml   query 出入参
  zdyn_tab_rules.tabl.xml / zdyn_tab_rulest.tobj.xml      访问规则表 + 维护对象
  zdyn_msg.msag.xml                            消息类（英文主语言 + 中文翻译）
  zfm_dyn_table_write / zfm_dyn_table_query / zfm_dyn_abap_run / zfm_dyn_check  rf.sush.xml   S_RFC 挂载 ×4
```
