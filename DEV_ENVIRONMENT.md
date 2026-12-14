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
| 带测试类的类 / MSAG 多语言 / TOBJ | **sap-for-agents `import/object?engine=abapgit`** | 驱动系统内已装的 abapGit `zcl_abapgit_objects=>deserialize`（a4h 已装，`$ABAPGIT` 包），本地 abapGit 文件集原样反序列化，含 `.clas.testclasses.abap` |
| 验证（aUnit / ATC / 读表 / ST22） | **sap-for-agents** | 每阶段 DoD 的执行通道 |
| 冲突规则 | — | a4h 是草稿区；**阶段收尾 abapGit diff 必须为 0**；系统侧实验代码不进 git，需要保留就先导出 |

**已知缺口（2026-12-14 实测，待网关侧解决）**：网关 `import/object`、`import/package`、`export/package` 的 devclass 校验只允许 `[A-Z0-9_$/]`，**拒绝连字符包名 `ZABAP-DYN-IO`**（系统本身支持，对象级 API 的 create/PUT/aUnit 均正常）。当前绕行：abapgit 引擎导入走临时 staging 包 `ZDYN_STAGE`（ZLOCAL）；正式解法二选一——放宽网关 `validate_devclass` 正则（源码 `src/export.rs`，用户项目）或改用无连字符包名（偏离 D1，需改 README/abapgit.xml）。**在缺口关闭前，阶段 2-5 带测试类的类先导入 staging 再验证 aUnit；DDIC（阶段 1）与无测试类对象不受影响，直接进 `ZABAP-DYN-IO`。**

**阶段 6 专项（FM 签名 v2，最高风险项）**：首选路径 = sap-for-agents 在系统内改名/删建 FM（`ZFM_DYN_TABLE_QUERY` / `ZFM_DYN_ABAP_RUN` + 全部签名变更）→ 立即在系统内做 RFC 调用冒烟 → abapGit 导出对齐本地 fugr XML → git 提交。**先系统后 git**，避免手编 XML 后才发现签名行为不符。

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

| 事务码 | 内容 | 计划位置 |
|---|---|---|
| SLG0 | 日志对象 `ZDYN`（BAL 审计用） | 阶段 6 部署清单 |
| SAAB | `ZDYN_CONTROL` 检查点组激活变式（默认 OFF，载荷留痕开关） | 阶段 6 部署清单 |
| STAUTHTRACE | `S_RFC` 实测（USOBX 挂 FM 名、校验用函数组名的确认） | 阶段 8 |
| SUIM | 规则表授权组派生值复核 | 阶段 8 |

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

**冒烟记录（2026-12-14，D12）**：对象创建/激活（class/prog/package + 传输自动挂 A4HK900202）✓；abapgit 引擎导入 `ZCL_DYN_MESSAGE`（含 4 个测试方法）+ `ZDYN_MSG`（56 条 EN）✓；aUnit 4/4 绿（修复行为差异 #1/#2/#3/#5 后）✓；冒烟对象已清理，`ZDYN_STAGE` staging 包保留作为 §2 缺口的绕行通道。本地 lint：`npm install --no-save @abaplint/cli` 后 `node_modules/.bin/abaplint` = 0 issue / 30 文件。
