# abap-dyn-io（ABAP 动态读写工具集）

给 AI agent / 外部系统用的三个 RFC 能力：**按白名单动态写表**、**按白/黑名单动态查询表**、**在内存里生成并执行 ABAP**。

SAP 侧命名与仓库对齐：包 `ZABAP-DYN-IO`（v2 起随仓库名 abap-dyn-io）、函数组 `ZAI_DYN`（不变，S_RFC 授权范围）、对象 `ZFM_*` / `ZCL_*` / `ZDYN_*`。abapGit 格式（`/src/` + `FOLDER_LOGIC=PREFIX`）。

> ⚠️ `ZFM_ABAP_RUN_MEM` 等价于"以 RFC 用户身份执行任意 ABAP"，请先读[已知限制与风险](#已知限制与风险)再决定它进哪个 client。
> ⚠️ `ZFM_DYN_TAB_QUERY` 的 `OPTIONS` 是原样进动态 WHERE 的通用查询面，只靠规则表圈表名，没有任何授权对象检查。

## 对象清单

| 对象 | 类型 | 说明 |
|---|---|---|
| `ZABAP-DYN-IO` | DEVC | 包 |
| `ZAI_DYN` | FUGR | 函数组，承载三个 RFC 函数模块 |
| `ZFM_DYN_TABLE_WRITE` | FM（RFC） | 动态写表薄壳，逻辑在 `ZCL_DYN_TABLE_WRITER` |
| `ZFM_DYN_TAB_QUERY` | FM（RFC） | 动态查询薄壳，逻辑在 `ZCL_DYN_TAB_QUERY` |
| `ZFM_ABAP_RUN_MEM` | FM（RFC） | 内存执行薄壳，逻辑在 `ZCL_ABAP_RUNNER` |
| `ZCL_DYN_TABLE_WRITER` | CLAS | 解析 JSON 行集合 → 校验 → 写库 |
| `ZCL_DYN_JSON_ROWS` | CLAS | `IV_DATA` 的 JSON 解析（纯语法层，不碰 DDIC） |
| `ZCL_DYN_MESSAGE` | CLAS | 消息类 `ZDYN_MSG` 的统一出口：取 T100 文本 + `E:` / `OK:` 前缀 |
| `ZCL_DYN_TAB_QUERY` | CLAS | 表名/字段校验 → 动态 SELECT → JSON |
| `ZCL_ABAP_RUNNER` | CLAS | 拼临时子程序池 → `GENERATE SUBROUTINE POOL` → `PERFORM` |
| `ZDYN_TAB_RULES` | TABL | 访问规则表：写白名单 + 查询白名单/黑名单（`MANDT` + `TABNAME` 为键） |
| `ZDYN_RFC_DB_FLD` | INTTAB | `ZFM_DYN_TAB_QUERY` 的 `FIELDS` 参数行结构 |
| `ZDYN_MSG` | MSAG | 消息类（主语言英文 + 中文翻译）：500-534 writer、600-608 query、700-711 runner |
| `ZFM_*` 的 SUSH | SUSH | USOBX 记录，把 `S_RFC` 挂到三个 FM 上 |

## 架构

```
RFC 调用方
   │
   ├─ ZFM_DYN_TABLE_WRITE ──► ZCL_DYN_TABLE_WRITER ──► ZDYN_TAB_RULES（写白名单）
   │        薄壳：搬返回值         │                   DD02L / DD03L（元数据）
   │                              │                   目标表（动态 Open SQL）
   │                              └─► ZCL_DYN_JSON_ROWS（IV_DATA 的 JSON 解析）
   │
   ├─ ZFM_DYN_TAB_QUERY ────► ZCL_DYN_TAB_QUERY ────► ZDYN_TAB_RULES（查询白/黑名单）
   │        薄壳：搬返回值                              RTTI 结构描述符
   │                                                   目标表（动态 Open SQL）→ JSON
   │
   └─ ZFM_ABAP_RUN_MEM  ───► ZCL_ABAP_RUNNER  ────► 临时子程序池（不落 TADIR/TRDIR）
            薄壳：搬返回值
```

约定：**逻辑全部在类里，FM 只是薄壳**。FM 的 RFC 签名被冻结，改行为请改类。
对外文本一律取自消息类 `ZDYN_MSG`：writer / runner 经 `ZCL_DYN_MESSAGE`（带 `E:` / `OK:` 前缀），query 直接 `MESSAGE ... INTO`。

## 快速开始

```abap
" 1) 只解析不写库，验证报文格式
CALL FUNCTION 'ZFM_DYN_TABLE_WRITE'
  EXPORTING iv_table = 'ZTEST_DEMO'
            iv_mode  = 'M'
            iv_data  = `[{"ID":"001","NAME":"Alice","AMOUNT":"100.00"},`
                    && ` {"ID":"002","NAME":"Bob","AMOUNT":"200.00"}]`
            iv_test  = 'X'
  IMPORTING ev_count = lv_count
            ev_msg   = lv_msg.

" 2) 只改传入的字段，其余保持库中原值（P 模式）；值给 "" 表示明确置空
"    JSON 用反引号字面量：|...| 模板里的 { } 是表达式分隔符
CALL FUNCTION 'ZFM_DYN_TABLE_WRITE'
  EXPORTING iv_table = 'ZTEST_DEMO'
            iv_mode  = 'P'
            iv_data  = `[{"ID":"001","AMOUNT":"300.00"},{"ID":"002","NAME":""}]`
  IMPORTING ev_count = lv_count
            ev_msg   = lv_msg.

" 3) 查表：只取两列，最多 20 行，结果是大写键的 JSON 数组
CALL FUNCTION 'ZFM_DYN_TAB_QUERY'
  EXPORTING query_table = 'SFLIGHT'
            rowcount    = 20
  TABLES    options     = lt_options      " WHERE 片段，每行 TEXT
            fields      = lt_fields       " FIELDNAME = CARRID / CONNID，空 = 全量
  IMPORTING data        = lv_json.

" 4) 内存里跑一段 ABAP，把结果从 cv_out 带回来
"    注意用反引号字面量：IV_SOURCE 里的 |...| 和 { } 必须原样传给临时池，
"    外面再套一层字符串模板会把 { lv_n } 在调用方这边求值。
CALL FUNCTION 'ZFM_ABAP_RUN_MEM'
  EXPORTING iv_source = `DATA lv_n TYPE i.
DO 5 TIMES.
  lv_n = lv_n + sy-index.
ENDDO.
cv_out = |sum={ lv_n }|.`
  IMPORTING ev_msg  = lv_msg
            ev_out  = lv_out.
```

---

## ZFM_DYN_TABLE_WRITE

### 签名

| 参数 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `IV_TABLE` | TABNAME | — | 目标表名，大小写不敏感 |
| `IV_MODE` | CHAR1 | `'M'` | `M` / `I` / `U` / `D` / `P`，大小写不敏感 |
| `IV_DATA` | STRING | — | 行集合 JSON，见下 |
| `IV_COMMIT` | CHAR1 | `'X'` | `X` = 写完 `COMMIT WORK AND WAIT` |
| `IV_TEST` | CHAR1 | `' '` | `X` = 只解析不写库 |
| `EV_COUNT` | I | | 处理行数 |
| `EV_MSG` | STRING | | 成功以 `OK:` 开头，失败以 `E:` 开头 |
| `ET_RETURN` | BAPIRET2_T | | 只在成功时追加一条 `S` / `ZAI` / `001` |

### IV_DATA JSON 格式

```json
[
  {"ID": "001", "NAME": "Alice", "AMOUNT": "100.00"},
  {"ID": "002", "NAME": "Bob",   "AMOUNT": "200.00"}
]
```

- **行集合**：顶层是行对象的**数组**，或者**单个行对象**（等价于一行）。`[]` 语法合法，但 writer 按"没有有效数据行"报错（消息 530）。
- **行对象**：`字段名: 值` 对。字段名不分大小写（统一转大写），必须在目标表里存在（消息 518）。
- **值必须是标量**，按 JSON 类型落到字段上：

  | JSON 值 | 落到字段上的内容 |
  |---|---|
  | 字符串 | 原样，转义已解码（`\n`、`\"`、`\\`、`\uXXXX`、中文、emoji 都可以），所以值里可以有 `;`、`=`、换行 |
  | 数字 | **按字面量**交给目标字段：`1.50` 还是 `1.50`，`1e3`、超长整数都不先转数值、不丢精度 |
  | `true` | `X` |
  | `false` / `null` | 空（= 显式传空值，P 模式据此区分"置空"和"不传"） |

- **拒绝**（都是 `E:`）：嵌套对象/数组（515）、同一行重复字段——大小写不同也算（516）、空键（517）、数组元素不是对象（513）、空行对象（514）、顶层是字符串/数字（511）、JSON 语法错误（510，后接 sXML 的原话）。
- **旧的 `NAME=VALUE;` 文本格式已停用，不做兼容**（512）。
- UTF-8 BOM、首尾空白都接受。行数上限见白名单 `MAX_ROW`；报文本身没有字节上限。

**值到字段的转换**就是 ABAP 的赋值转换（`<字段> = 值`），**不按字段类型做额外校验**。a4h 实测：

| 目标字段类型 | 传入 | 结果 |
|---|---|---|
| 整数 / `DEC` 小数位 0 | `1.5` | 四舍五入成 2，**不报错** |
| 整数 | `1e3`、超出范围的数 | 报错（消息 519） |
| `DEC(2)` | `1.5` / `12.345` | `1.50` / `12.35` |
| 数值列 | 非数字串 | 报错（消息 519）；前导空格会被忽略（`" 12"` → 12） |
| `NUMC` | `"123"` | 右对齐补零；`"1.5"` 会变成 `0015` 这种垃圾值，**不报错** |
| `DATS` / `TIMS` | `"20260101"` / `"123456"` | 正常。**只认内部格式**：`"2026-01-01"`、`"10:30:00"` 被按字符截断成无效值，**不报错** |
| 字符类 | 超长字符串 | 静默截断到字段长度 |
| 任意 | `""` / `null` / `false` | 初始值 |

### IV_MODE 语义

| 模式 | 实际语句 | 语义 | 主键为空 |
|---|---|---|---|
| `M` | `MODIFY` | upsert：存在则整行更新，不存在则插入 | 报错 |
| `I` | `INSERT ... ACCEPTING DUPLICATE KEYS` | 插入，重复键跳过 | 允许 |
| `U` | `UPDATE` | 整行更新，目标行不存在则跳过 | 报错 |
| `D` | `DELETE` | 按主键删除，只需传主键字段 | 报错 |
| `P` | `SELECT SINGLE` + 合并 + `UPDATE` | 只改传入的字段，其余保持库中原值 | 报错 |

**整行语义警告**：`M` / `I` / `U` / `D` 都是"整行写"——**没传的字段按初始值写入，会把库里原值清掉**。要保留原值请用 `P`。

**P 模式注意**：

- 逐行一次 `SELECT SINGLE` + 一次 `UPDATE`，大批量慢，不要用它灌数据。
- 并发语义是 **last-write-wins**：读和写之间别人做的修改会被覆盖。
- 目标行必须存在，否则 `E:` 并 `ROLLBACK WORK`。
- 值给 `""`、`null` 或 `false` 会把该字段明确置空（区别于"不传"）。
- `IV_TEST='X'` 时 P 模式不读库，所以**不校验目标行是否存在**。

### 白名单（`ZDYN_TAB_RULES.WRITE_ALLOW`）

不在规则表里的表、或 `WRITE_ALLOW` 不为 `'X'` 的表，一律拒绝，不看表名前缀。规则表字段见[访问规则表](#访问规则表-zdyn_tab_rules)。

### 权限

1. 白名单命中（存在 + `WRITE_ALLOW='X'` + 未过期）。
2. `AUTHORITY-CHECK OBJECT 'S_TABU_DIS' ID 'ACTVT' FIELD '02' ID 'DICBERCLS' FIELD <DD02L-AUTHCLASS>`，即目标表权限组的"更改"权限。

只查表级权限组，**不查 `S_TABU_LIN`**（行级授权）。

### 返回值约定

- `sy-subrc = 4`（部分行未处理：重复键被跳过 / 目标行不存在）**仍算成功并提交**，`EV_MSG` 是 `OK: T mode M, N row(s) submitted, some skipped/not found`（消息 533）。
- 其它 `sy-subrc` 或运行期异常 → `E:` + `ROLLBACK WORK`。
- `IV_TEST='X'` → `OK: Dry run, N row(s) parsed, nothing written`（消息 531）。
- **判断成败看 `EV_MSG` 前缀**，`ET_RETURN` 失败时是空的。

### 错误返回（`ZDYN_MSG` 500-534）

不抛异常，失败统一放 `EV_MSG`，文本取自消息类：

| 号 | 场景 |
|---|---|
| 500 | `IV_TABLE` 为空 |
| 501 | `IV_MODE` 不是 M/I/U/D/P |
| 502 | `IV_DATA` 为空 |
| 503 | 表不存在或未激活 |
| 504 | 表类型不可写（既不是 `TRANSP` 也不是 `POOL` / `CLUSTER`） |
| 505 | 不在白名单 |
| 506 | 在白名单里但 `WRITE_ALLOW` 不是 `X` |
| 507 | 白名单条目已过期 |
| 508 | 没有 `S_TABU_DIS` 更改授权 |
| 509 | 行数超过 `MAX_ROW` 上限 |
| 510 | JSON 语法错误（后接 sXML 的原话） |
| 511 | 顶层不是数组/对象，而是字符串、数字 |
| 512 | 传的是旧的 `NAME=VALUE;` 文本格式 |
| 513 | 数组元素不是对象 |
| 514 | 行对象里一个字段都没有 |
| 515 | 字段值是嵌套对象/数组 |
| 516 | 同一行重复字段 |
| 517 | 字段名为空 |
| 518 | 目标表没有这个字段 |
| 519 | 值转不成字段类型（后接字段名和值） |
| 520 | 主键字段为空 |
| 521 | 表没有主键字段，`P` 模式不可用 |
| 522 | 绑定工作区失败 |
| 523 | `P` 模式 `SELECT` 抛异常（后接异常原话） |
| 524 | `P` 模式找不到目标行（后接 WHERE 条件） |
| 525 | `P` 模式 `UPDATE` 抛异常（后接异常原话） |
| 526 | `P` 模式 `UPDATE` 返回非 0 |
| 527 | `MODIFY` / `INSERT` / `UPDATE` / `DELETE` 返回非 0/4，已回滚 |
| 528 | 写库时运行期异常（后接异常原话），已回滚 |
| 529 | 运行期构造行类型失败（后接异常原话） |
| 530 | 没有解析出有效数据行（如 `[]`） |
| 531 | 成功（S）：dry run |
| 532 | 成功（S）：`P` 模式 |
| 533 | 成功（S）：部分行未处理 |
| 534 | 成功（S）：全部处理 |

---

## ZFM_DYN_TAB_QUERY

与 `RFC_READ_TABLE` 同形的通用查询：表名 + 字段子集 + 自由 WHERE 片段 + 分页，结果以 JSON 返回。适合 agent 做"先看结构再取数"。

### 签名

| 参数 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `QUERY_TABLE` | DD02L-TABNAME | — | 表名，大小写不敏感 |
| `NO_DATA` | SONV-FLAG | `SPACE` | `X` = 只回 `FIELDS` 元数据，`DATA` 返回 `[]` |
| `ROWSKIPS` | I | `0` | 跳过的行数（`OFFSET`），负数按 0 |
| `ROWCOUNT` | I | `0` | 最多返回行数（`UP TO n ROWS`），`0` = 100000 |
| `DATA` | STRING | | JSON：成功是**行数组**（键为大写字段名，压缩无空白）；失败是 `{"ERROR":"..."}` |
| `OPTIONS` | `/SAPDS/RFC_DB_OPT` | | WHERE 片段，每行 `TEXT`（长度随结构，a4h 上是 CHAR255；标准系统多为 72），多行**直接首尾相接**后作为动态 WHERE |
| `FIELDS` | `ZDYN_RFC_DB_FLD` | | 输入：`FIELDNAME` 列表（空 = 全量）；输出：回填 `LENGTH` / `TYPE` / `KEY` / `FIELDTEXT` |

### 调用示例

```abap
DATA lt_options TYPE STANDARD TABLE OF /sapds/rfc_db_opt.
DATA lt_fields  TYPE STANDARD TABLE OF zdyn_rfc_db_fld.
DATA lv_json    TYPE string.

APPEND VALUE #( text = `CARRID = 'AA' AND CONNID = 0017` ) TO lt_options.
APPEND VALUE #( fieldname = 'CARRID' ) TO lt_fields.
APPEND VALUE #( fieldname = 'FLDATE' ) TO lt_fields.

CALL FUNCTION 'ZFM_DYN_TAB_QUERY'
  EXPORTING query_table = 'SFLIGHT'
            rowcount    = 100
  TABLES    options     = lt_options
            fields      = lt_fields
  IMPORTING data        = lv_json.
" lv_json = [{"CARRID":"AA","FLDATE":"2026-12-01"},...]；出错时 = {"ERROR":"..."}
```

### 行为要点

- **白名单 + 黑名单**（都取自 `ZDYN_TAB_RULES`，`TABNAME` 列支持 `CP` 通配，如 `PA*`）：
  - 先判黑名单：命中任一 `QUERY_DENY='X'` 的行 → 拒绝（消息 608）。
  - 再判白名单：必须命中至少一行 `QUERY_ALLOW='X'`，否则拒绝（消息 607）。**没有任何启用的白名单行时全部拒绝**（"清空 = 关闸"），没有代码内默认放行。
- **`OPTIONS` 是原样的 SQL 片段**：代码只做去空行/去首尾空白，不做任何语法或语义过滤。能查什么完全由白名单决定。
- **多行 `OPTIONS` 是直接拼接的，行间不补空格**（a4h 实测：断在字面量中间 `'A` / `A'` 也能查）。不要指望"一行一个条件"自动分隔，断行位置自己保证语义。
- **只做表级准入，不做 `AUTHORITY-CHECK`**：不查 `S_TABU_DIS` / `S_TABU_LIN` / `S_TABU_CLI`，调用方（`S_RFC`）能调这个 FM 就能读白名单里所有表的全部列、全部 client。
- **字段子集**：字段名转大写后在表结构（递归展开 INCLUDE）里必须存在，否则报错（消息 602）；带子集时按所选列排序分页，全量时按主键排序分页。
- `NO_DATA='X'` 时也会回填 `FIELDS` 元数据（取自 DDIC），可用来"只看结构"。
- 分页在数据库端完成（`UP TO n ROWS OFFSET m ROWS`）。

### 错误返回

不抛异常、不写 `SY-SUBRC`，错误统一放 `DATA` 的 `ERROR` 键，文本取自消息类 `ZDYN_MSG` 600-608：

| 号 | 场景 |
|---|---|
| 600 | 表名为空 |
| 601 | 表不存在或未激活（`DD02L` 无 `A` 版） |
| 602 | 字段不属于表 |
| 603 | 字段子集结构创建失败 |
| 604 | 动态 SELECT 失败（含 WHERE 片段语法错、超时等） |
| 605 | RTTI 结构解析失败 |
| 607 | 不在查询白名单 |
| 608 | 命中查询黑名单 |

---

## ZFM_ABAP_RUN_MEM

### 签名

| 参数 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `IV_SOURCE` | STRING | — | 只写方法体语句 |
| `IV_TEST` | CHAR1 | `' '` | `' '` 执行 / `'X'` 只生成 / `'C'` 只语法检查 |
| `IV_MAXLINE` | I | `500` | 源码行数上限，**含空行** |
| `EV_PROG` | PROGNAME | | 临时子程序池名（`C` 模式为空） |
| `EV_MSG` | STRING | | `OK:` / `E:`，文本取自 `ZDYN_MSG` 700-711 |
| `EV_LINES` | I | | 调用方源码行数，不含包装行 |
| `EV_OUT` | STRING | | `cv_out` 的值；运行期出错时保留出错前已赋的值 |

### IV_SOURCE 写法

工具会自动包一层，你只写中间的语句：

```abap
PROGRAM.                                    " 自动加
FORM run CHANGING cv_out TYPE string.       " 自动加
  <你的语句，每行自动前置两个空格>
ENDFORM.                                    " 自动加
```

- 要把结果带回，**赋值给 `cv_out`**（`string`）。
- 不要自带 `PROGRAM.` / `REPORT` / `FORM` / `ENDFORM.`——首个非空行以这些开头会被直接拒绝（会导致生成嵌套包装）。
- 自己的变量在语句里用 `DATA` 声明。
- 源码里的 `CRLF` 会先归一为 `LF`，避免行尾 `0D` 混进生成的源码。

### IV_TEST 三态

| 值 | 行为 | 占临时池名额 | `EV_PROG` |
|---|---|---|---|
| `' '` | 生成并执行 | 是 | 临时池名 |
| `'X'` | 生成但不执行（验证 GENERATE 阶段） | 是 | 临时池名 |
| `'C'` | 仅 `SYNTAX-CHECK`，不生成 load | 否 | 空 |

语法错误的行号已换算回**你的源码行号**（`source line N`），不是池源码行号。

### 返回文本（`ZDYN_MSG` 700-711）

失败带 `E: ` 前缀（700-705、707、709、710），成功带 `OK: ` 前缀（706、708、711）：

| 号 | 文本 |
|---|---|
| 700 | `IV_SOURCE is empty` |
| 701 | `No S_DEVELOP authorization (subrc=&), in-memory run denied` |
| 702 | `IV_SOURCE must contain statements only, no PROGRAM./REPORT/FORM wrapper` |
| 703 | `IV_SOURCE has no statement` |
| 704 | `Source too long, & lines > limit &` |
| 705 | `Syntax error at source line &, word "&"`，后接内核的语法错误原话 |
| 706 | `Syntax check passed, & line(s), nothing generated` |
| 707 | `Generate failed, sy-subrc=& at source line &, word "&"`，后接内核原话 |
| 708 | `Compiled & line(s) as &, not executed` |
| 709 | `Pool & not found (roll area changed?) or PERFORM failed` |
| 710 | `Runtime error in pool`，后接异常原话 |
| 711 | `Executed & line(s) in &` |

### 权限

```
AUTHORITY-CHECK OBJECT 'S_DEVELOP'
  ID 'DEVCLASS' FIELD '$TMP'
  ID 'OBJTYPE'  FIELD 'PROG'
  ID 'OBJNAME'  FIELD 'ZAI_DYN'
  ID 'P_GROUP'  FIELD ' '
  ID 'ACTVT'    FIELD '01'.
```

`OBJNAME` 硬编码（v2 起 = `ZAI_DYN`，原值 `ZFM_ABAP_RUN_MEM` 已随 FM 改名作废），**不要随手改**——改了所有已按该对象授出的权限会一次性失效。

### 异常与限制

- 运行期异常跨程序边界传回后转成 `E: runtime error in pool: ...`，正常情况下不产生 ST22 dump。
- **只能兜住基于类的异常**：`ASSERT` 失败、`MESSAGE TYPE 'A'/'X'`、内核级错误仍会 dump。
- 跨过程捕获后 `get_text( )` 只剩包装语，真因在 `previous` 里（代码已取 `previous`）。
- 临时子程序池**不主动删除**，同一内部会话里反复调用会累积并占内存。
- 没有执行超时保护，一段死循环能挂住工作进程。

---

## 访问规则表 `ZDYN_TAB_RULES`

writer 和 query 共用一张表，键是 `MANDT + TABNAME`（**按 client 隔离**，换 client 要重新播种）。

| 字段 | 类型 | 说明 |
|---|---|---|
| `MANDT` | CLNT(3) | 键，client |
| `TABNAME` | CHAR(30) | 键，目标表名，**填大写**。query 侧支持 `CP` 通配（`PA*`） |
| `WRITE_ALLOW` | CHAR(1) | writer 白名单：`'X'` 才放行 |
| `QUERY_ALLOW` | CHAR(1) | query 白名单：`'X'` 才放行 |
| `QUERY_DENY` | CHAR(1) | query 黑名单：`'X'` 拒绝，优先于白名单 |
| `MAX_ROW` | INT4 | writer 单次行数上限；`0` = 默认 10000；只有小于默认值时才生效 |
| `VALID_UNTIL` | DATS(8) | writer 用：过期日，空 = 长期有效；早于 `sy-datum` 即拒绝 |
| `CHANGED_BY` / `CHANGED_ON` / `REMARK` | CHAR(12) / DATS(8) / CHAR(60) | 备注用，工具不会自动填 |

典型配法：

| TABNAME | WRITE_ALLOW | QUERY_ALLOW | QUERY_DENY | 含义 |
|---|---|---|---|---|
| `ZTABL00001` | X | X | | 可写可查 |
| `SFLIGHT` | | X | | 只读 |
| `PA*` | | X | | HR 整族可查 |
| `PA0008` | | | X | 单独禁掉一张 |

注意：`VALID_UNTIL` 只对 writer 生效，query 不看过期日。

---

## 部署清单（v2）

1. **导入**：abapGit 拉取本仓库即可，`.abapgit.xml` 已配好 `/src/` + `PREFIX`；根目录 `README.md` 会被映射为 README 对象。
2. **规则表** `ZDYN_TAB_RULES`：TOBJ 维护对象随包传输，SE54 生成 SM30 维护对话框（一次性手工步骤），或用 SE16N 维护。按 client 播种；query 在没有任何 `QUERY_ALLOW` 行时拒绝一切查询（清空=关闸）。
3. **授权**：
   - `S_RFC`：`RFC_TYPE=FUGR`，`RFC_NAME=ZAI_DYN`（函数组不变）。USOBX 里挂的是 FM 名，实际校验用的是函数组名，建议用 STAUTHTRACE 实测一次。
   - `S_DEVELOP`（runner `ZFM_DYN_ABAP_RUN` 用）：`OBJNAME=ZAI_DYN`（v2 新值，原 `ZFM_ABAP_RUN_MEM` 已改名），`ACTVT=01`，其余字段见 runner 章节。
   - `S_TABU_DIS` **读写分开**：writer 需要 `ACTVT=02`（更改），query 需要 `ACTVT=03`（读取）——都按目标表的 `DICBERCLS`。
4. **BAL 审计**：SLG0 建日志对象 `ZDYN` + 子对象 `TOOL`（手工步骤，abapGit 不可传输）；SLG2 定期清理 job。未建时审计优雅降级（log_id 为空，不阻断业务）。
5. **LOG-POINT**：SAAB 建检查点组 `ZDYN_CONTROL` + 激活变式（默认 OFF）；LOG-POINT 语句在 ACID 建好后启用（编译期依赖检查点组存在）。
6. **专用 RFC 服务用户**：最小授权集 `S_RFC` + `S_TABU_DIS`（02/03 按需）；runner 仅 dev client 附加 `S_DEVELOP`。
7. **client 选择**：`ZFM_DYN_ABAP_RUN` 建议只在开发 / 测试 client 启用。

## 已知限制与风险

按影响排序，前四条属于安全边界，建议上线前处理。

| # | 问题 | 位置 |
|---|---|---|
| 1 | **内存执行任意 ABAP = 远程代码执行**。唯一防线是一条 `S_DEVELOP`（`OBJNAME` 硬编码），且借的是"创建"权限做"执行"授权 | `zcl_abap_runner.clas.abap:84` |
| 2 | **有了 runner，writer / query 的全部防护可被绕过**：生成的代码可以直接读写任何表，白名单和 `S_TABU_DIS` 都失效。三个工具要一起评估 | — |
| 3 | **三个工具都没有留痕**：无应用日志、不落 `IV_SOURCE` / `IV_DATA` / `OPTIONS`、不填目标表审计字段。事后无法回溯谁在何时跑了什么、读了写了什么 | 三个类 |
| 4 | **query 没有任何授权对象检查**：能调 FM 就能读白名单里所有表的全部列、全部 client（`OPTIONS` 可写 `MANDT = '000'`）。圈面的唯一手段是规则表 | `zcl_dyn_tab_query.clas.abap:144` |
| 5 | **跨 client 写入**：`MANDT` 只在为空时兜底填 `sy-mandt`，显式传 `MANDT=100` 会被接受。RFC 下 `sy-mandt` 固定所以不触发，本地调用会 | `zcl_dyn_table_writer.clas.abap:227` |
| 6 | 整行语义（`M`/`I`/`U`/`D`）会静默清空未传字段，无告警 | `zcl_dyn_table_writer.clas.abap:263` |
| 7 | `CHAR` 字段超长**静默截断**（数值类型会报错，字符不会） | `zcl_dyn_table_writer.clas.abap:214` |
| 8 | `POOL` / `CLUSTER` 表被放行，但池表簇表不能用 `INSERT`/`UPDATE`/`MODIFY`/`DELETE` 写，必然运行期错误。应该只允许 `TRANSP` | `zcl_dyn_table_writer.clas.abap:154` |
| 9 | 不查 `S_TABU_LIN`，绕过 SM30 时行级授权失效 | `zcl_dyn_table_writer.clas.abap:385` |
| 10 | **规则表可自引用**：把 `ZDYN_TAB_RULES` 自己加进白名单即可自行扩权（改写/读取规则），代码没有硬编码排除 | `zcl_dyn_table_writer.clas.abap:41` |
| 11 | `ZDYN_TAB_RULES` 的授权组不在仓库里显式维护，是激活时按交付类别自动派生的默认值（a4h 上 `DD02L-AUTHCLASS = 00`）。别的系统拉取后可能是别的值，哪些角色因此能读/改这张表要在目标系统用 SUIM 确认 | `zdyn_tab_rules.tabl.xml` |
| 12 | 错误路径无条件 `ROLLBACK WORK`，本地调用时会回滚调用方未提交的 LUW | `zcl_dyn_table_writer.clas.abap:307` |
| 13 | `IV_COMMIT=' '` 时函数不提交，但 RFC 调用结束时服务端是否隐式 commit 需实测确认 | — |
| 14 | **值到字段没有类型级校验**，全靠 ABAP 赋值转换：整数列收到 `1.5` 被静默四舍五入、`DATS` / `TIMS` 收到带分隔符的写法变成无效值、`NUMC` 收到 `1.5` 变成 `0015`，都不报错 | `zcl_dyn_table_writer.clas.abap:214` |
| 15 | `IV_DATA` 先整体解析成内表再逐行处理，超大报文的内存占用约是原文的两倍；只有行数上限，没有字节上限 | `zcl_dyn_json_rows.clas.abap` |

## 开发约定

- **改行为改类**（`ZCL_*`），不要往 FM 壳里加逻辑。
- **FM 签名冻结**：加参数必须删除重建函数模块。
- **不要随手改 runner 的 `OBJNAME`（现值 `ZAI_DYN`）**，否则已授出的权限全部失效。
- 权限检查、动态 SQL 的异常兜底、行数上限是刻意设计，不要为了"方便"删掉。
- **错误文本走消息类 `ZDYN_MSG`**，代码里不手拼英文句子：writer / runner 用 `ZCL_DYN_MESSAGE=>error( )` / `=>success( )`（带 `E:` / `OK:` 前缀），query 直接 `MESSAGE eNNN(zdyn_msg) INTO`。号段：writer 500-534、query 600-608、runner 700-711，新加消息在对应段内顺延。
- 消息号在代码里是 `iv_no = NNN` 字面量，没有符号常量。改号、加号要对 `src/zdyn_msg.msag.xml`（英文在 `T100`，中文在 `T100_TEXTS`）和代码两边一起改，改完跑 `ZCL_DYN_MESSAGE` 的单测——它会把 T100 里每个号都取一遍。
- T100 的 `&` 占位符每个实参只保留 50 个字符，数据库异常这类长文本走 `ZCL_DYN_MESSAGE` 的 `iv_detail`。
- 仓库主语言是 `E`，abapGit 拉取时会把消息类的主语言也设成 `E`，中文以翻译（语言 `1`）形式入库。
- 本地静态检查：仓库根目录跑 `abaplint`（配置 `abaplint.json`）。

## 目录结构

```
.abapgit.xml                                   abapGit 配置（包 ZABAP-DYN-IO）
abaplint.json                                  abaplint 规则
README.md                                      本文件
src/
  package.devc.xml                             包描述
  zai_dyn.fugr.xml                             函数组 + 三个 FM 的签名与属性（REMOTE_CALL=R）
  zai_dyn.fugr.saplzai_dyn.abap                函数组主程序
  zai_dyn.fugr.lzai_dyntop.abap                全局声明
  zai_dyn.fugr.zfm_dyn_table_write.abap        写表薄壳
  zai_dyn.fugr.zfm_dyn_tab_query.abap          查询薄壳
  zai_dyn.fugr.zfm_abap_run_mem.abap           内存执行薄壳
  zcl_dyn_table_writer.clas.abap               写表实现（494 行）
  zcl_dyn_table_writer.clas.testclasses.abap   写表单元测试
  zcl_dyn_json_rows.clas.abap                  IV_DATA 的 JSON 解析（260 行）
  zcl_dyn_json_rows.clas.testclasses.abap      解析器单元测试
  zcl_dyn_message.clas.abap                    ZDYN_MSG 出口（92 行）
  zcl_dyn_message.clas.testclasses.abap        消息出口单元测试
  zcl_dyn_tab_query.clas.abap                  查询实现（398 行）
  zcl_dyn_tab_query.clas.testclasses.abap      查询单元测试
  zcl_abap_runner.clas.abap                    内存执行实现（219 行）
  zcl_abap_runner.clas.testclasses.abap        runner 单元测试
  zcl_*.clas.xml                               类定义与描述（VSEOCLASS）
  zdyn_tab_rules.tabl.xml                      访问规则表定义
  zdyn_rfc_db_fld.tabl.xml                     query 的 FIELDS 行结构
  zdyn_msg.msag.xml                            消息类（英文 + 中文翻译）
  zfm_dyn_table_write           rf.sush.xml    S_RFC 挂载（USOBX）
  zfm_dyn_tab_query             rf.sush.xml    S_RFC 挂载（USOBX）
  zfm_abap_run_mem              rf.sush.xml    S_RFC 挂载（USOBX）
```
