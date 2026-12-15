# DEV_ENVIRONMENT.md — 开发环境与工作流

> 配套 [DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md)。定义"本地 git ⇄ a4h"的开发环：对象落系统的通道、验证通道、同步规则。
> 结论：**git 是唯一事实源；a4h（ABAP Platform 816）是验证区；开发动作经 sap-for-agents 执行，不走手工 SE80。**

## 1. 环境拓扑

```
本地仓库 ZDYN_TOOL（abap-dyn-io）
  ├─ abap/*.xml（abapGit 格式，git 事实源）
  ├─ abaplint 本地检查
  └─ GitHub Actions：abaplint CI（push/PR）
        │                        ▲
        │ abapGit 全量同步        │ 快路径：sap-for-agents REST
        ▼                        │（创建/修改/激活/aUnit/ATC/读表/ST22）
a4h（ABAP Platform 816，dev client）
  ├─ 包 ZABAP-DYN-IO
  └─ GUI 手工项（仅 4 个，见 §5）
```

## 2. 事实源与同步规则

| 场景 | 通道 | 说明 |
|---|---|---|
| 首次/全量同步（阶段收尾） | **abapGit 拉取** | git → 系统，含 XML 元数据（MSAG 翻译随包走，无需手工） |
| 阶段内快迭代（对象创建/修改/激活） | **sap-for-agents** | 直接落系统，收敛后以 abapGit 导出对齐 git |
| 文件集导入（带测试类的类 / MSAG 多语言 / TOBJ / 经典 DDIC） | **RFC FM `Z_DYN_IMPORT_ABAPGIT`（ZDYN_TOOLS 包，环境工具不入产品库）** | 自建导入器 = 桥 `Z_SFA_BRIDGE` op=import_files 的 transport 增强版；payload `{"package","transport","files":[{path,filename,data_b64}]}`，经 `POST /api/rfc` 调用。**无 devclass 校验（连字符包可用）、支持传输相关包（abapGit checks-transport 显式给值）**。已验证：CLAS 含 testclasses、MSAG 双语、TABL/TTYP/TOBJ 经典反序列化 |
| 验证（aUnit / ATC / 读表 / ST22） | **sap-for-agents** | 每阶段 DoD 的执行通道 |
| 冲突规则 | — | a4h 是草稿区；**阶段收尾 abapGit diff 必须为 0**；系统侧实验代码不进 git，需要保留就先导出 |

**MSAG XML 格式纪律（2026-12-14 血泪教训）**：abapGit 的 msag 格式 = `<T100A>`（类头）+ `<T100>` 容器内 **E 行（每行必须带 `<ARBGB>`）** + `<T100T>`（类描述）+ `<T100_TEXTS>` 容器内 `<item>` 行（翻译，无 ARBGB）。仓库旧文件行内缺 `<ARBGB>`，导入会产生 arbgb='' 的孤儿行（SELECT 查不到但污染表）——已重建 `zdyn_msg.msag.xml` 为规范格式。改 XML 后**每次导入都要重建 payload**（不要复用旧 base64）。

**INTF 导入通道与 payload 路径纪律（2026-12-15 实测）**：
- `Z_DYN_IMPORT_ABAPGIT` 导入 **INTF 在 a4h/816 必炸**：`SEO_INTERFACE_CREATE_COMPLETE` 内部传输登记链在内核抛 EU651 "Invalid parameter OBJECT/OBJECTCLASS"（全 LSEO* 家族 17.6 万行与相关类池均无此字面量，内核行为；abapGit 引擎与上游 main 同构无补丁；DDIC/CLAS/MSAG/TOBJ 不受影响）。INTF 改走网关 ADT 端点 `POST /api/objects/{type}/{name}/create`（body：`description` 必填 + `devclass` + `transport` + `source`，一次建壳、写源、激活，已验证 7/7）；**INTF 已存在后的更新**走 `PUT /api/objects/{type}/{name}/source`（导入器的 update 路径同样调 SEO create，必炸）；
- payload 的 `files[].path` 必须是 `/src/`（**带前导斜杠**）：传 `src/` 时文件不匹配 abapGit 起始文件夹，被静默过滤——表现为 `OK:true` + 空 LOG 的假成功（对象一个都没建）；
- 网关 `/api/rfc` 的 `string_outputs` 值不接受 `null`（报 `MaxLen` 契约错），字符串/整型 EXPORT 统一走 `auto_outputs`；
- 对象已登记在某个未释放请求里（如 ADT create 挂 A4HK900208、导入器挂 A4HK900210）后，ADT 写入必须传**同一个**请求号，跨请求写入报 `ExceptionResourceLockConflict`；
- 网关 `GET objects/class/*/source` **不含测试类**（只回主 include）：测试类只能经导入器（abapGit `.clas.testclasses.abap`）落库；主源码与测试类改动要分两路确认。

**已知缺口（待网关侧解决，当前已完全绕开）**：网关 `import/object`、`import/package`、`export/package` 的 devclass 校验只允许 `[A-Z0-9_$/]`，拒绝连字符包名（系统本身支持）。现走 `Z_DYN_IMPORT_ABAPGIT`（RFC 层无此校验）；导出快照用桥 `op=serialize`（同样无校验）。若用户愿意改网关 `validate_devclass` 正则（`src/export.rs`），两条通道可并存。

**在线仓库约束（2026-12-15 实测）**：包 `ZABAP-DYN-IO` 挂上在线 abapGit 仓库后，`Z_DYN_IMPORT_ABAPGIT`（files-mode）拒绝导入——报 "package ZABAP-DYN-IO has an online repo; files mode refused"。替代通道：**主包含/接口源码走 ADT PUT source**（快路径不变，测试包含未动时首选，本次三编排器即走此路）；全量同步走桥 `pull`（先 commit+push 到 GitHub，桥从在线仓库拉）。MSAG/TOBJ/DDIC 等经典反序列化场景同理改走桥 pull。

**阶段 6 专项（FM 签名 v2，2026-12-15 实测完成）**：删建路径 = gateway `DELETE /api/objects/func/{n}`（锁进所属请求）→ `POST /api/objects/func/{n}/create`（body：`group`+`devclass`+`transport`+`rfc_enabled`+`description` 必填+`source`）→ RFC 冒烟 → 桥 `Z_SFA_BRIDGE` op=serialize（payload `{type,name}` 对象级）回吐规范 XML 对齐本地。**实测坑位**：
- FM 签名 `TYPE c LENGTH n` 过不了保存扫描器（"Parameter LENGTH declares no type"——扫描器把 LENGTH 当参数名）→ 用 DDIC 元素（char3）；
- RFC 模块**全部参数必须 VALUE()**（含 EXPORTING 结构/表与 IMPORTING 表参数），否则激活 "only parameters with pass by value are allowed"；
- 删除对象会把锁放进其所属请求（如 A4HK900186）→ 后续同对象写入必须传该请求号；`tabl` 删除要 `?transport=`（锁所属请求）；
- RFC 调用冒烟：`/api/rfc` 直调新 FM，`struct_outputs` 字段规格必须对象数组（`[{"name":...}]`），不接受字符串数组；
- 导出对齐用 `Z_SFA_BRIDGE` op=serialize（payload `{"type":"FUGR","name":"ZAI_DYN"}`），返回 `files[].{filename,data_b64}`，文件名已是 abapGit 形态，直接落盘 src/。**SUSH 文件名陷阱**：SUSH 登记名 = FM 名补齐 30 字符 + `RF`（32 字符，文件名含一串空格）——两份文件名只差一个空格就会造成幽灵对象（2026-12-15 实例：13 空格版残留，abapGit 拉取会在系统凭空造 31 字符 SUSH）；对齐时以桥序列化输出为准逐文件比对。另：FM 删建会在系统自动生成 SUSH 记录，v1 遗留 ×2（`ZFM_ABAP_RUN_MEM`/`ZFM_DYN_TAB_QUERY`）未清、无影响。

**阶段 8+ 增量入库补齐（2026-12-15 完整性检查）**：部署自检 `ZFM_DYN_CHECK`（RFC，无入参，EXPORTING es_result/ev_data，薄壳调 `ZCL_DYN_CHECK=>run_full`）当时系统侧已建、git 只回吐了类 + MSAG 811——FM 源、fugr.xml FUNCTION 条目、SUSH 三件漏库，违反"阶段收尾 diff=0"。本次按既有三 FM 的桥序列化形态补齐（签名自 `run_full` 反推；**下次同步时须以桥 serialize 输出为准逐文件 diff 确认**，有出入以系统为准再对齐）。纪律入册：**新增 FM 与其配套类同批 serialize 回吐**，收尾按 README 对象清单逐项对数，防止"类入库、壳漏库"。

**在线仓库 pull 通道与幽灵 FM 事故（2026-12-15 实测）**：
- 桥的 `pull`/`import_files` 不填 abapGit deserialize 的 `checks-transport`（报 "No transport request was supplied"）——**用 runner 直调 abapGit API 等价 GUI Pull**：`zcl_abapgit_repo_srv=>get_instance( )->get( <repo key，见 repo_list> )` → `refresh( )`（在 zif_abapgit_repo 基接口上，online 子接口没有）→ `deserialize_checks( )` → 填 `checks-transport-transport` + overwrite/warning_package/data_loss/delete_tabl_with_data 四个决策表全 `c_yes` → `deserialize( is_checks = ... )`；
- **fugr.xml 的 `<FUNCTIONS>` 段是函数集事实源**：pull 按 XML 重整函数组——XML 缺 FM 条目会把系统现役 FM 从函数库删掉（本次 WRITE/QUERY 被删，func create 重建恢复）。FM 增删必须走"func create → 桥 serialize → fugr.xml 对齐 → commit"闭环，禁止只建系统不进 git；
- func create 激活失败会留**幽灵 TFDIR 行（FMODE 空）+ 孤儿包含（LZxx$nn/Uxx）**：后续 func create 报 "A FUNCTION already exists"、abapGit 激活被拖炸、整组主程序 SAPL 崩（runner 全灭）。恢复阶梯（本次走通）：runner 直删 TFDIR 残行 → abapGit 导入若仍炸 → `RS_FUNCTION_DELETE` 清幽灵 → `RS_DELETE_PROGRAM` 删孤儿包含（CUA `$` 包含的参数名是 PROGRAM/SUPPRESS_POPUP，不是 PROGNAME/SUPPRESS_POPUPS）→ 终极：gateway DELETE fugr 后从 git 全量重导入。**runner 挂了时的修复通道 = 网关 `/api/abap/run`**（$TMP 类包装，独立于 ZAI_DYN，`out->write` 出输出）；
- CLAS 经 ADT create 建（不落测试包含注册、序列化出空壳 XML）后**主包含 PUT 可能静默不落**（written:false / replace 报成功但 GET 不变）——唯一可靠通道 = git 全三元组经 abapGit 导入；`.clas.xml` 头必须带 `<WITH_UNIT_TESTS>X</WITH_UNIT_TESTS>`（存根序列化头缺它 → 测试包含不注册 → aUnit 静默少测）。

**CLAS 导入完整性纪律（2026-12-15 实测）**：导入 CLAS 必须带**全三元组**（`.clas.abap` + `.clas.testclasses.abap` + `.clas.xml`）——缺测试类的残缺导入会让 abapGit 删掉测试 include 且不清 `WITH_UNIT_TESTS` 元数据，留下 "Missing include ...CCAU" 的坏包含结构（ATC P1），`force_regen` 也修不回来，唯一修复 = 按锁所属请求删除后全三元组重建。

**CLAS 重导混合态陷阱（2026-12-15 评审收口实测）**：用导入器**重导已存在的 CLAS**（本次 4 个写策略瘦身版）时，SEO 方法大纲残留旧方法——主源码变成"新 execute + 旧 bind_table 声明/实现 + 游离 `protected section.`"的混合态，且**能编译激活、aUnit 照样全绿**（execute 已是新逻辑），只会在 abapGit diff 里现形（LOCAL 胖 REMOTE 瘦）。修复：网关 `PUT /api/objects/class/{n}/source` 全量源码重写主 include（LOCK→PUT→UNLOCK→activate 一气呵成，带锁所属请求号），大纲随源码重解析归净；不必删建。**纪律：导入后不能只看导入器 OK——必须 `GET source` 回读比对行数/关键词**（本次回读发现 75 行 ≠ 本地 54 行才现形）。

**RFC 会话类缓存（2026-12-15 阶段8 冒烟实测）**：导入类的新版本后，网关连接池里的**在用 RFC 连接仍持有旧 ABAP 会话的类版本**——FM 冒烟会继续跑旧代码（本次 P 模式连跑三次旧逻辑 528，而 abap/run 直调新类全绿）。修复：`POST /api/s/{system}/admin/reload`（连接池换代 + 签名缓存清理），之后新会话加载新类。冒烟前凡动过类，一律先 reload。

**ATC 变体纪律（2026-12-15）**：a4h 系统 ATC 定制默认变体是 `ZABAP_CLOUD_DEVELOPMENT`——本项目 D11 明确不兼容 ABAP Cloud，用它会得到 98 条全是"on-prem 能力"的噪音（GENERATE/AUTHORITY-CHECK/RFC 全被标）。**必须显式传 `variant: "DEFAULT"`**（on-prem 标准变体）：全量 16 条（0 P1），其中真缺陷 2 条已修（BAL_DB_SAVE 的 EXCEPTIONS 清单里 `NUMBER_RANGE_ERROR` 不在其接口、BAL_T_LGNM 排序表非键条件读），其余 14 条均为设计即如此（GENERATE 本体/技术串不翻译/ROLLBACK 职责/全表读匹配/SELECT SINGLE 唯一），ATC 复验通过。

**方法/组件短描述通道（2026-12-15 实测）**：方法短文本不在 ABAP 源码里，abapGit 瘦身 XML（只有 `VSEOCLASS`/`VSEOINTERF` 头）不携带 → 系统里全部方法描述为空。打通的链路：
- 底层：`VSEOMETHOD` 等 `VSEO*` 是**只读视图**（UPDATE 编译期即拒 "database view is not writeable"）；组件短文本物理表 = **`SEOCOMPOTX`**（TRANSP；键 CLSNAME+CMPNAME+LANGU，DESCRIPT CHAR60；TDDAT 无授权组 → 直改无 S_TABU_DIS 阻拦）。写入通道 = `ZFM_DYN_ABAP_RUN` 直改（UPDATE，缺行 INSERT 兜底）；
- 回吐：桥 `op=serialize` 的 CLAS 与 INTF 序列化器都会把非空描述吐成 `<DESCRIPTIONS><SEOCOMPOTX><CMPNAME/LANGU/DESCRIPT>` 块（全空则整个元素省略）→ 回写本地 XML 入库；
- **round-trip 警告：abapGit 导入不带 `<DESCRIPTIONS>` 的 XML 会清空系统里已有组件描述**（`update_descriptions_compo` 先删后插，空表 = 全删；实测导入一次 runner/meta_ddic 描述即被清零）——所以描述必须随 XML 入库，XML 是描述的唯一持久层；
- 语言：对象级 DESCRIPT 全英文（LANGU=E），方法描述保持英文、≤60 字符；
- 传输：导入器的 `transport` 参数必须传**父 workbench 请求（K）**，传 task（S）报 "Request/task has incorrect type"（实测 A4HK900215=S → 换父 A4HK900214 成功）；
- osql 补充限制：不支持聚合（COUNT/GROUP BY 报 409），IN 列表过大（~20 项）同样 409——按对象分次查。

## 3. sap-for-agents 能力映射（阶段 → 操作）

| 阶段 | 操作 | sap-for-agents 能力 |
|---|---|---|
| 1 | DDIC：`ZDYN_S_*`/`ZDYN_T_*` 结构与表类型、`ZDYN_TAB_RULES` 加列、TOBJ、ACID | 创建/激活 DDIC 对象 |
| 2 | 接口 `ZIF_DYN_*` ×7 | 创建/激活 class |
| 3 | 服务实现 `ZCL_DYN_META_DDIC/RULE_DB/AUTH_SAP/AUDIT_BAL/JSON_ROWS/MESSAGE` | 创建/修改/激活 class + aUnit |
| 4 | 策略 `ZCL_DYN_INSERT/.../_PATCH` ×5 | 同上 |
| 5 | 编排器 ×3 | 同上 |
| 6 | FM 改名与签名 v2（`zai_dyn` 函数组） | func 删建/激活 + RFC 冒烟 |
| 7 | ATC 全量检查 | ATC 运行 |
| 8 | 规则表播种验证、T100 中英翻译抽查、ST22 异常路径分析 | 读透明表 / ST22 分析 |

## 4. 每阶段验证基线（DoD 执行方式）

1. 本地：abaplint 0 错误；
2. a4h：对象激活 0 错误（检查 sap-for-agents 激活返回的 ABAP 结果，激活失败信息在结果里而非传输层）；
3. a4h：aUnit 全绿（`sap-for-agents` 运行，替身注入路径零 DDIC 依赖）；
4. 阶段收尾：abapGit diff = 0，git 提交。

里程碑 M1-M5 各自的系统验证清单见 DEVELOPMENT_PLAN.md §3 对应阶段的 DoD。

## 5. GUI 手工项（sap-for-agents 不覆盖，部署/验证时进系统操作）

| 事务码 | 内容 | 计划位置 | 状态 |
|---|---|---|---|
| SLG0 | 日志对象 `ZDYN` + 子对象 `TOOL` | 阶段 6 部署清单 | ✅ 2026-12-15 已建；BAL 审计端到端验证通过（见下） |
| SAAB | 检查点组 `ZDYN_CONTROL`（LOG-POINT 默认 OFF）。**ACID 有类 API**（包 SAAB：`CL_AAB_OBJECT_FACTORY` 等 13 类；2026-12-15 修正 12-14 结论——"无 abapGit/ADT 通道" ≠ "无 API"）；abapGit 亦有 ACID 序列化器（`zdyn_control.acid.xml` 随包） | 阶段 8 收尾 | ✅ 2026-12-15：组已建（默认 OFF）+ 三编排器 LOG-POINT 语句已启用 + API 开关手册（见下） |
| STAUTHTRACE | `S_RFC` 实测（USOBX 挂 FM 名、校验用函数组名的确认） | 阶段 8 | ✅ 2026-12-15 程序化等价（RFC 会话内 AUTHORITY-CHECK + USOBX/USOBT 直查，见下） |
| SUIM | 规则表授权组派生值复核 | 阶段 8 | ✅ 2026-12-15 程序化等价（AGR_1251 直查，见下） |
| SE54 | `ZDYN_TAB_RULES` SM30 维护对话框生成（TOBJ 维护对象已随包传输；abapGit/OBJ_GENERATE 只登记维护对象，**不生成对话框**——`VIEW_MAINTENANCE_CALL` 的 GENERATE_MAINT_TOOL_IF_MISSING 为部署期备选） | 部署期 | ⬜ |

### 阶段 8 手工项收口记录（2026-12-15，全部程序化完成）

**① SLG0 —— 已完成并验证**：`ZDYN`/`TOOL` 建立后端到端实测：FM 调用 → 信封 `LOG_ID`（BALOGNR）回传 ✓ → BALHDR 头落库（obj=ZDYN/TOOL，extnumber=调用摘要，user=DEVELOPER）✓ → 消息数据按 LOG_HANDLE 压缩落 **BALDAT 簇表** ✓（注意：本版本消息**不在经典 BALM 表**——BALM 全空，按 LOGNUMBER 查消息查不到；SLG1 展示不受影响）。错误路径的调用同样留痕。

**② SAAB —— 已完成（2026-12-15，程序化）**：`ZDYN_CONTROL` 已建（TADIR ACID + `AAB_ID_PROP` DEF_MODE=0，与官方 DEMO 组同形态 = 三语句默认 OFF）。三个编排器入口已插入 `LOG-POINT ID zdyn_control SUBKEY 'WRITE'/'QUERY'/'RUN' FIELDS ...`（OFF 态零行为变化，aUnit 101/0 回归通过）。**开关运行手册（API，无需 GUI）**：

```abap
DATA(lo_grp) = cl_aab_object_factory=>get_instance( )->get_checkpoint_group( 'ZDYN_CONTROL' ).
lo_grp->set_activation_mode( logpoint = abap_true ).
lo_grp->activate( sync_imode = abap_true ).   " 留痕开启
" …… 用完：
lo_grp->delete_log( ).                        " 无 RETURNING，语句调用
lo_grp->deactivate( sync_imode = abap_true ).
```

实测教训：① `activate` 不传 `sync_imode` 只写 DB、不刷当前内部会话的检查点缓存——连接池在用会话看不到，**必须 sync_imode=X**；② `get_log_iterator` 默认 `DONT_FLUSH`，记录在应用服务器内存，要 `with_flush = if_aab_api_types=>flush_modes-all_servers` 才读得到；③ `delete_log` 无 RETURNING 参数，不能写进表达式；④ `get_variant` 只加载已存在变式（不创建）——**直接对组激活取代"预建命名变式"**，设计意图（默认 OFF、按需留痕）不变；⑤ 迭代器 ENTRY-T 的 text 字段不含 FIELDS 值（载荷在 RTM handle 深层，SAAB 日志视图可看全值）。

**③ STAUTHTRACE —— 已完成（2026-12-15，程序化等价）**：RFC 会话内（runner，用户 DEVELOPER）`AUTHORITY-CHECK S_RFC (RFC_TYPE=FUGR, RFC_NAME=ZAI_DYN, ACTVT=03)` → **rc=0** ✓（每一次成功的 RFC 调用本身即 S_RFC 通过的证据）。附带发现：① 该用户 S_RFC 的 `RFC_NAME='*'` 通配（假函数组也 rc=0）——比 README 最小集宽，dev client 可接受、生产收紧；② USOBX 4 行：三现役 FM + v1 遗留 `ZFM_DYN_TAB_QUERY`（USOBX 挂 FM 名、内核校验用函数组名，遗留行无影响）；③ USOBT 无 S_RFC SU24 值提议（S_RFC 检查不依赖 SU24，内核按组名直接判）。

**④ SUIM —— 已完成（2026-12-15，程序化等价，AGR_1251 直查）**：`S_TABU_DIS`/`DICBERCLS` 授权行 2904 行；**精确授权组 '00' 的角色 = 0 个**；`'*'` 通配 58 个（ZAP_BC_ABAP_DEVELOPER_5、SAP_IUUC_DIALOG、SAP_BC_CUS_ADMIN 等——这些角色的用户可读写全部授权组）。评估：工具暴露面 = 精确组 00 面 0 + 通配 58（环境既有现实）；RFC 服务用户 DEVELOPER 的 `S_TABU_DIS 00 (02/03)` 为直接 profile（rc=0/0）。若要收紧：按 README 规则表建议给 `ZDYN_TAB_RULES` 改专用 AUTHCLASS 并同步角色。

## 6. 环境前提与授权

- a4h：ABAP Platform 816，dev client 开发；`ZFM_DYN_ABAP_RUN`（runner）仅在 dev client 启用；
- **包 `ZABAP-DYN-IO` 于 2026-12-14 重建在软件组件 HOME 下**（标准 ABAP 语言版本）。首次创建经网关 ADT 路径默认落 ZLOCAL（cloud-ready 组件 → 对象默认 cloudDevelopment 语法，禁本地类测试类、GENERATE、经典 RFC），已删除重建。网关 `create` 端点的 `software_component` 参数静默回退 ZLOCAL，HOME 包需走原生 ADT 创建文档（`pak:transport` 内 `softwareComponent` + `attributes packageType="development" recordChanges="true"`）；HOME 包传输相关，对象写入由网关自动建本地请求（实测 A4HK900202）；
- sap-for-agents 网关的 RFC 用户：`S_RFC`（`RFC_TYPE=FUGR`，`RFC_NAME=ZAI_DYN`）+ 开发权限（`S_DEVELOP`：DEVCLASS=`ZABAP-DYN-IO`，ACTVT 01/02）+ 表维护（播种 `ZDYN_TAB_RULES` 需 `S_TABU_DIS`）；
- 语法版本：7.52+ 语法与 deep RFC 参数在 816 已验证可用（2026-12-13 实测）。

## 7. 边界说明

- **包名连字符已实测（2026-12-14，a4h/816）**：`ZABAP-DYN-IO` 经网关 ADT 路径创建成功、TADIR 注册正常；测试接口以 `devclass: ZABAP-DYN-IO` 挂载并激活成功（冒烟对象已清理）。已知边缘：Eclipse ADT 编辑器 UI 把对象**重挂**到连字符包可能报 "illegal character"（SAP 社区记录）——本工作流不经 GUI，遇到时改用网关操作。a4h/ED1 上存在大量 SAP 标准连字符包（EA-PS-SE、ID-SD-CN 等），数据模型长期支持此命名。注意：现代命名推荐仍是字母/数字/下划线，若未来目标系统收紧校验，回退方案为 `ZABAP_DYN_IO`；
- 动态 SQL、`GENERATE SUBROUTINE POOL`、`AUTHORITY-CHECK` 均为 on-prem 能力：本环境 = ABAP Platform 私有部署，**不声明 ABAP Cloud/BTP 兼容**（与 README v2 的兼容范围声明一致）；
- 消息类 `ZDYN_MSG` 的主语言与中文翻译由 abapGit XML 随包传输，不经手工；
- 若 sap-for-agents 网关不可用时的降级路径：abapGit 拉取 + SE80 手工激活/跑测（慢路径，仅在网关故障时使用）。

## 8. a4h/816 已验证的运行时行为差异（2026-12-14 实测，写 v2 代码必须遵守）

以下行为在 a4h（816）与 ed1（752）上均实测复现（`abap/run` 快照 + 持久类 + aUnit 三路验证），与原开发环境存在差异，v2 代码按此约束编写：

| # | 行为 | 正确写法 |
|---|---|---|
| 1 | **单引号字符字面量的尾随空格在 VALUE/&& 上下文被切除**：`VALUE 'E: '` 实际得到 `'E:'`（`c LENGTH 3` 同样被切）；反引号字面量与字符串模板保留空格 | 尾随空格语义的常量一律用反引号：``VALUE `E: ` `` |
| 2 | **CP 模式的尾随空格被切**：`lv_text CP '* '` 等效 `CP '*'`（永真） | "以空格结尾"类判断用末字符比较：`substring( val = lv_text off = strlen( lv_text ) - 1 len = 1 ) = space` |
| 3 | **MESSAGE 的占位符实参按登录语言格式化数值**：INT4 `1000` 渲染为 `1.000` | 整数/日期占位实参先 `string = iv_arg`（内部格式：无千分位、YYYYMMDD）再传 MESSAGE |
| 4 | **严格 SQL 语法默认开启**：SELECT 列表必须逗号分隔（classrun 片段与测试类同适用） | 一律写 `SELECT a, b FROM ... WHERE f = @x` |
| 5 | **aUnit 的语法检查比对象激活更严**：激活成功 ≠ 测试可跑；SELECT 结果的内联声明（`INTO TABLE @DATA(...)`）行类型推断为 generic 时，传 `N(3)` 参数报 not compatible | 测试类里表类型/行变量显式声明；T100-MSGNR 是 CHAR3，与 SYMSGNO（N3）互传需 `CONV` |
| 6 | **MSAG 写入两个网关缺陷**（用户项目待修）：① 结构化 `PUT msag messages` 写出的 T100 行 `SPRSL=''`（ADT messageClass PUT 文档缺 `adtcore:language`）；② `import/object` 两引擎均不落 T100 文本。当前修复通道：`abap/run` 片段直修 T100（读坏行→补 SPRSL→MODIFY 重插），中文翻译待网关修复或片段方案扩展 | — |
| 7 | **abaplint 工具边界**（v757 配置实测）：① `ALIASES` 语句报 parser_error——接口成员一律用 `zif_*=>/zif_*~` 全名引用，不用别名；② `check_syntax` 不建模友元——测试类直驱的私有方法/类型提为公开（如 RULE_DB 的 `match_rules`）；③ `check_syntax` 非全类型检查：`ABAP_ENCU`（本系统不存在的 DDIC 类型）与 NUMC(2) 字段收字母字面量两例漏网、真编译才炸 | 新代码过 abaplint 后，编译级复核走网关 `POST /api/objects/{type}/{name}/syntax`（回填 GET source 检查） |
| 8 | **CONDENSE 只认空格**（与 §8 #2 CP 尾空格同族）：`\n`/`\t` 开头的输入经 CONDENSE 归一后首字符仍是控制符——JSON 解析按 RFC 8259 WS 显式跳过空白，禁止依赖 CONDENSE 做语义判断 | 空白归一用 `cl_abap_char_utilities=>newline/horizontal_tab/cr_lf` 显式比较 |
| 9 | **`PERFORM ... IF FOUND` 不重置 sy-subrc**：FORM 内最后一条语句留下的 subrc（如空表 `LOOP AT` 的 4）会泄漏给调用方——runner 的 `IF sy-subrc <> 0` 池丢失判定被误触发，任何以 subrc≠0 语句结尾的用户源码都报假 710 | wrap 模板在 `ENDFORM.` 前追加 `sy-subrc = 0.`（成功路径强制归零，710 只可能来自真池丢失）；2026-12-15 已修 + 回归测试 `t_run_subrc_leak` |

**冒烟记录（2026-12-14，D12）**：对象创建/激活（class/prog/package + 传输自动挂 A4HK900202）✓；abapgit 引擎导入 `ZCL_DYN_MESSAGE`（含 4 个测试方法）+ `ZDYN_MSG`（56 条 EN）✓；aUnit 4/4 绿（修复行为差异 #1/#2/#3/#5 后）✓；冒烟对象已清理，`ZDYN_STAGE` staging 包保留作为 §2 缺口的绕行通道。本地 lint：`npm install --no-save @abaplint/cli` 后 `node_modules/.bin/abaplint` = 0 issue / 30 文件。
