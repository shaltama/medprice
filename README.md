# 医械智研 · MedPrice RAG

**在安卓手机上完全本地化检索 18.4 万条医疗设备中标记录，用硅基流动 DeepSeek 做问答，可选联网补充资料。**

- 本地向量化：`mobile_rag_engine`（Rust + ONNX Runtime，HNSW + BM25 混合检索），模型为 `bge-small-zh-v1.5` INT8（512 维 / 24 MB），全部在手机 CPU 上运行。
- 结构化统计：18.4 万行同时写入本地 SQLite，支持精确过滤、分组、均值/中位数，避免"RAG 算不准数"的通病。
- 原始明细表：每条回答下方可展开命中明细（设备/品牌/型号/采购单位/中标单位/日期/金额），进入筛选表后可按品牌、型号、设备过滤，并可复制 CSV。
- 大模型：任意 **OpenAI 兼容**接口（硅基流动 / DeepSeek 官方 / OpenAI / OpenRouter / 本地 Ollama 等），可一键拉取模型列表并选择，流式输出 + Function Calling。
- 向量预置：18.4 万条记录的向量在**构建机上一次算好**随包下发，手机端导入直接查表，跳过绝大部分 ONNX 推理。
- 联网搜索：博查 / Tavily / Serper 三选一，由模型在本地数据不足时自主决定是否调用。

---

## 1. 架构

```
assets/data/medical_devices.csv.gz (7.3 MB, UTF-8)
        │  解压 + 流式解析（自动识别 GBK）
        ▼
   ┌─────────────────────────────┐
   │  SQLite: records (18.4 万行) │──聚合──> 设备画像文档（约 800~3000 条）
   └─────────────────────────────┘──分页──> 明细批次文档（8 条/批）
                    │                              │
                    │                              ▼
                    │                 mobile_rag_engine 本地向量索引
                    │                 bge-small-zh-v1.5 INT8 · HNSW + BM25
                    ▼                              │
             query_price_table                     │ search_price_records
                    ▲                              ▲ search_device_profiles
                    └──────────┬───────────────────┘
                               │  Function Calling
                     DeepSeek V4 Flash（硅基流动）
                               │
                        web_search（可选）
```

### 为什么是"向量检索 + SQL 统计"双通道

纯 RAG 擅长语义召回，但不擅长聚合计算：问"2024 年 64 排 CT 均价"，向量检索只能召回若干条片段，让大模型自己算，既慢又容易错。本应用把两件事拆开：

| 能力 | 实现 | 适用问题 |
|---|---|---|
| 精确统计 | `query_price_table` → SQLite（参数化 SQL） | 均价、中位数、区间、计数、品牌/年份分组、金额排行 |
| 语义检索 | `search_price_records` → HNSW + BM25 | "县医院买的口腔 CT"、"带探头的便携彩超" |
| 品类画像 | `search_device_profiles` → 聚合文档 | "这类设备一般多少钱、有哪些主流品牌" |
| 外部信息 | `web_search` → 博查/Tavily/Serper | 厂商背景、产品参数、政策、最新行情 |

模型通过 Function Calling 自行选择工具，最多 4 轮；最终答案里的 `[S1]`、`[S2]` 对应可展开的来源列表。

---

## 2. 快速开始

### 环境

| 项目 | 要求 |
|---|---|
| Flutter | 3.35.3+（Dart 3.9.2+） |
| Android | API 24（Android 7.0）及以上，建议真机 6 GB RAM |
| JDK | 17 |
| Android SDK | Platform 36、Build-Tools 36.0.0、**NDK 27.0.12077973** |
| Rust | **必需**：`mobile_rag_engine` 不提供预编译 `.so`，首次构建会用 cargokit 从源码编译 `rag_engine_flutter` |

### 构建

```bash
flutter pub get
flutter run                 # 调试
flutter build apk --release # 产物 build/app/outputs/flutter-apk/app-release.apk
```

> **首次构建必须编译 Rust 原生库**（`aarch64-linux-android`），需要本机具备可用的 Rust 宿主工具链
> （Windows 上需 MSVC 或 MinGW-w64 链接器）以及 Android NDK，耗时通常 10~30 分钟，并会从 crates.io 拉取依赖。
> 后续构建有缓存，只需几十秒。

### 构建产物与 ABI 说明

- 已构建产物：`dist/医械智研-1.0.0-arm64.apk`（约 95 MB，arm64-v8a，含 16.7 MB 预置向量，debug 密钥签名，可直接侧载安装）。
- 仅打包 **arm64-v8a**：`model-pack.json` 的 `architecture` 固定为 `arm64`，且 cargokit 需为每个 ABI 单独编译 Rust。
  32 位或 x86 设备会因缺少 `librag_engine_flutter.so` 而崩溃，因此 `android/app/build.gradle.kts` 在
  `buildTypes.release.ndk.abiFilters` 中显式收敛 ABI（Flutter 插件会在 `buildTypes` 上写入全部默认 ABI，必须在它之后覆盖）。

### Windows 构建环境（本机已验证）

```bash
set JAVA_HOME=<JDK 17>
set ANDROID_HOME=<Android SDK，需 platform-36 / build-tools 36.0.0 / NDK 27.0.12077973>
set ANDROID_NDK_HOME=%ANDROID_HOME%\ndk\27.0.12077973
set FLUTTER_ROOT=<Flutter SDK 根目录>
set PATH=%USERPROFILE%\.cargo\bin;<MinGW-w64 bin>;%JAVA_HOME%\bin;%PATH%
flutter build apk --release --target-platform android-arm64
```

`FLUTTER_ROOT` 必须显式设置：cargokit 的 `run_build_tool.cmd` 用 `%FLUTTER_ROOT%\bin\cache\dart-sdk\bin\dart`
调用 Dart，缺失时 `pub get` 静默失败、Gradle 仍报成功但产物里没有 `librag_engine_flutter.so`。

### 首次使用三步

1. **设置 → 大模型接口**：选择服务商预设（或自填 Base URL）→ 填 API Key →「拉取模型列表」选一个模型 → 点「测试连接」。
2. **数据与索引 → 选择规模 → 开始导入并建立索引**。建议先用「快速体验」（约 3~6 分钟）。
3. 回到「问答」直接提问，例如：*2024 年 64 排 CT 的中标均价和中位价分别是多少？*

### 支持的服务商

| 预设 | Base URL | 说明 |
|---|---|---|
| 硅基流动 | `https://api.siliconflow.cn/v1` | 国内直连，DeepSeek / Qwen 等 |
| DeepSeek 官方 | `https://api.deepseek.com/v1` | `deepseek-chat`、`deepseek-reasoner` |
| OpenAI | `https://api.openai.com/v1` | 需要海外网络 |
| OpenRouter | `https://openrouter.ai/api/v1` | 聚合多家模型 |
| 本地 Ollama | `http://127.0.0.1:11434/v1` | 可免 API Key；手机端需写局域网 IP（如 `http://192.168.1.10:11434/v1`） |
| 自定义 | 任意 | 只要实现 `POST /chat/completions` 与 `GET /models` |

「拉取模型列表」调用 `GET {Base URL}/models`，兼容 OpenAI（`data[].id`）、Ollama（`models[].name`）与直接数组三种返回结构；失败时会给出 HTTP 状态与原始报错。

### 可选：联网搜索

设置 → 联网搜索 → 打开开关，选择服务商并填入 Key：

| 服务商 | 申请地址 | 说明 |
|---|---|---|
| 博查 Bocha | open.bocha.cn | 中文结果好，返回 `summary` 摘要 |
| Tavily | tavily.com | 英文/学术资料强 |
| Serper | serper.dev | Google 结果 |

未配置 Key 时开关仍可打开，但模型调用会得到"缺少 Key"的提示，不会中断问答。

### 设置项与生效范围

| 设置 | 作用 |
|---|---|
| 召回条数 topK | `search_price_records` 的默认返回条数（画像检索取其一半） |
| 回答长度上限 max_tokens | 每次请求大模型的输出上限 |
| 向量 / 关键词权重 | 传给 `searchHybrid` 的 `vectorWeight` / `bm25Weight` |
| 最大工具轮次 | Function Calling 最多迭代几轮（最后一轮强制不再调工具） |
| 联网搜索开关 | 作为**对话页开关的默认值**；对话页每次提问可单独切换，以对话页为准 |
| 服务商预设 | 仅填充 Base URL 与 Key 提示，不锁定服务商；自定义可填任意 OpenAI 兼容地址 |
| 模型 | 支持预设候选、服务端拉取列表、手动输入三种方式 |

---

## 3. 数据与索引

### 内置数据

- 原始文件：`医疗设备采购成交中标价格.csv`（**GBK** 编码，184,184 行）
- 随包资源：`assets/data/medical_devices.csv.gz`（UTF-8，184,173 行，7.3 MB）
- 字段：`序号 / 设备名称 / 品牌 / 型号 / 采购单位 / 中标单位 / 中标日期 / 中标金额 / 中标金额（万元）`
- 清洗规则：去掉全空行与无设备名的行；品牌「略 / 无 / 不详」按空值处理；非法日期（如 `1900-01-00`）置空；金额无法解析置空；金额 ≤ 0 视为缺失。

### 索引规模预设

| 预设 | 设备画像 | 明细条数 | 向量片段（约） | 预计耗时 |
|---|---|---|---|---|
| 快速体验 | 800 | 12,000 | 2,300 | 3~6 分钟 |
| 标准 | 3,000 | 60,000 | 10,500 | 15~25 分钟 |
| 全量 | 约 9,900 | 184,173 | 32,000 | 40~90 分钟 |

耗时取决于手机 CPU。导入过程可随时取消，已完成的部分会保留；结构化表写入是事务批处理（400 行/批），即使中途退出也可以重跑。

### 预置向量（跳过手机端推理）

18.4 万条记录在手机上逐个 embedding 需要 30~90 分钟。为此把这一步搬到构建机：

```bash
# 1. 导出「App 会送进向量引擎的全部文档文本」（与运行时同一套构造函数）
dart run tool/dump_docs.dart assets/data/medical_devices.csv.gz build/precomputed/docs.jsonl

# 2. 用同一个 ONNX 模型批量算向量，按 int8 量化写入资源文件
python tools/build_precomputed_vectors.py
#   -> assets/precomputed/vectors.bin（16.7 MB，32,876 条 × 512 维 int8）

# 3. 正常打包即可，资源会自动进 APK
flutter build apk --release --target-platform android-arm64
```

- 手机端 `EmbeddingService.embed()` 先查表（sha256(归一化文本) 前 16 字节为键），命中直接返回向量，未命中才回落 ONNX 推理，因此**即使表不全也只会变慢、不会出错**。
- 缓存实现是对 `mobile_rag_engine` 的最小补丁，位于 `packages/mobile_rag_engine/lib/services/precomputed_embedding_cache.dart`，通过 `dependency_overrides` 接入，不修改上游发布包。
- 文本一致性由 `tool/dump_docs.dart` 保证：它直接调用 App 运行时的 `RagDocText.batch / profile`，与手机端逐字相同。
- 更换嵌入模型或改动文档格式后，必须重跑上面两步，否则会全部未命中。

### 分块策略

- **明细**：每 8 条记录拼成一段，用「；」连接成单段落（避免引擎按行切分产生 18 万个碎片），长度约 500~600 字符，低于 `maxChunkChars=900` 的上限。
- **画像**：按设备名称聚合，包含样本量、年份跨度、均价、成交区间、Top 6 品牌及出现次数。

### 导入其他表格

「导入其他 CSV」支持任意含「设备名称」列的表格（UTF-8 / GBK 自动识别），列名可略有差异（如「采购人」「成交金额」）。导入会覆盖现有数据并重建索引。

---

## 4. 本地嵌入模型

`assets/mobile_rag/` 下三个文件：

| 文件 | 大小 | 说明 |
|---|---|---|
| `model.onnx` | 24,010,842 B | `Xenova/bge-small-zh-v1.5` 的 INT8 量化版 |
| `tokenizer.json` | 439,125 B | 同仓库 tokenizer |
| `model-pack.json` | — | manifest，含 SHA-256、维度、语言 |

`model-pack.json` 中的哈希会在引擎首次加载时校验，任何不一致都会抛 `RagModelPackException`。校验值：

```
model.onnx      sha256 15b717c382bcb518ba457b93ea6850ede7f4f1cd8937454aa06972366cd19bcc
tokenizer.json  sha256 48cea5d44424912a6fd1ea647bf4fe50b55ab8b1e5879c3275f80e339e8fae26
```

### 更换模型

引擎要求 ONNX 输入只含 `input_ids` / `attention_mask`（可选 `token_type_ids`），输出 `last_hidden_state`，且所有输入被截断到 512 token。

```bash
# 1. 导出（示例：bge-base-zh-v1.5）
pip install optimum[exporters]
optimum-cli export onnx --model BAAI/bge-base-zh-v1.5 --task feature-extraction ./onnx_out

# 2. INT8 量化（可选，体积减半以上）
python -m onnxruntime.quantization.preprocess --input onnx_out/model.onnx --output prep.onnx
python -m onnxruntime.quantization.quantize --input prep.onnx --output model_int8.onnx --per_channel

# 3. 生成 manifest（自动算哈希）
python tools/make_model_pack.py \
  --model assets/mobile_rag/model.onnx \
  --tokenizer assets/mobile_rag/tokenizer.json \
  --dim 768 --preset bge-base-zh-int8 \
  --model-id BAAI/bge-base-zh-v1.5 --revision main --language Chinese
```

> **换模型必须重建全部向量**（不同模型的向量不可比较）：数据页 →「仅重建向量索引」。
> 维度（384 / 512 / 768 / 1024）必须与 `embeddingDimension` 一致。

---

## 5. 工具定义

模型可调用的四个函数（`lib/ai/tool_engine.dart`）：

```jsonc
// 1) 精确统计
{"name": "query_price_table",
 "arguments": {"device": "CT", "brand": "GE", "yearFrom": 2023, "yearTo": 2024,
               "minWan": 100, "maxWan": 2000,
               "aggregate": "stats|list|top", "groupBy": "brand|device|year|buyer|supplier",
               "limit": 20}}

// 2) 明细语义检索
{"name": "search_price_records", "arguments": {"query": "县医院口腔CT", "topK": 6}}

// 3) 品类画像
{"name": "search_device_profiles", "arguments": {"query": "彩色多普勒超声", "topK": 4}}

// 4) 联网搜索（需开启）
{"name": "web_search", "arguments": {"query": "联影 uCT 760 参数", "count": 5}}
```

所有 SQL 均为参数化查询，`groupBy` 列名走白名单，`LIKE` 做了 `%`/`_` 转义。

---

## 6. 目录结构

```
lib/
├── main.dart                      # 依赖注入 + 启动
├── core/formatters.dart           # 金额/日期/中位数格式化
├── data/
│   ├── csv_parser.dart            # 流式 CSV 状态机 + GBK 自动解码
│   ├── models/device_record.dart  # 记录模型、列名映射、RAG 行文本
│   ├── record_repository.dart     # SQLite：写入、过滤、分组统计、分页
│   ├── rag_index_service.dart     # mobile_rag_engine 封装（两个 collection）
│   ├── import_service.dart        # 导入编排：CSV→SQLite→画像→批次→索引
│   └── settings_store.dart        # SharedPreferences 配置
├── ai/
│   ├── llm_client.dart            # OpenAI 兼容：SSE 流式 + tool_calls + /models 列表
│   ├── web_search.dart            # 博查 / Tavily / Serper
│   ├── tool_engine.dart           # 工具 schema + 执行 + 来源台账
│   └── chat_controller.dart       # 多轮工具调用编排、系统提示词
└── ui/
    ├── theme.dart
    ├── pages/                     # 启动、问答、数据、设置
    └── widgets/                   # 消息气泡、来源面板、模型选择面板
    └── pages/detail_table_page.dart # 原始明细筛选表

packages/mobile_rag_engine/        # 本地补丁：预置向量查表（dependency_overrides 接入）
tool/dump_docs.dart                # 构建期导出文档语料（纯 Dart）
tools/build_precomputed_vectors.py # 构建期批量算向量 -> vectors.bin
```

---

## 7. 隐私

- 中标数据、向量索引、SQLite 全部在应用沙盒内，不上传。
- API Key 存于 `SharedPreferences`（明文，仅本机），不写入日志。
- 每次问答只发送：系统提示词 + 用户问题 + 命中的片段（含金额与单位名）。
- 关闭联网搜索时，除硅基流动外不发生任何外部请求。

---

## 8. 已知限制

1. **金额异常值**：原表存在少量单位错误（如 421,980 万元），均值会被拉高，建议优先看中位数；系统提示词已要求模型注明口径。
2. **全量索引成本高**：3.2 万片段的 HNSW 索引约占 40~60 MB 存储，首次构建 40 分钟以上，低端机建议用「标准」。
3. **设备名极分散**：55,202 个不同设备名，长尾品类画像样本少（≥3 条才生成）。
4. **表结构固定**：导入新 CSV 必须包含「设备名称」列，否则报错。
5. **未做 OCR**：仅支持文本 CSV，不支持扫描件或 PDF 表格。
6. **API Key 明文存储**：如需更高安全性，可接入 `flutter_secure_storage`。
7. **APK 体积**：预置向量占 16.7 MB（int8 量化，32,876 条），成品约 95 MB；如需减包可只保留「快速体验」范围的向量。
8. **预置向量需随数据更新**：改动 CSV 或文档模板后，不重跑构建脚本会导致全部未命中（功能仍正确，只是变慢）。

---

## 9. 常见问题

**Q: 启动卡在"正在加载本地向量模型"？**
首次启动需要把 24 MB 模型从 assets 复制到沙盒，并初始化 ONNX Runtime，5~15 秒属正常。若超过 60 秒，检查设备剩余存储是否 > 200 MB。

**Q: 提示"未找到「设备名称」列"？**
CSV 表头不匹配。可用文本编辑器确认首行包含 `设备名称`（允许 `设备`、`产品名称`）。

**Q: 检索不到结果，但表里有数据？**
说明只完成了结构化导入、向量索引为空。到数据页执行「仅重建向量索引」。

**Q: 明明导入过，重启后「本地向量索引」仍显示未构建、片段 0、来源 0？**
1.0.0 存在统计口径缺陷：`MobileRag.instance.getStats()` 的 `collectionId` 默认是 `defaultCollectionId`，
而本应用的数据写在 `price_records` 与 `device_profiles` 两个 collection 里，全局统计因此恒为 0。
1.0.1 起改为分别读取两个集合再求和，并在卡片上显示「明细批次 N 片 · 设备画像 M 片」的分项，
可直接看出数据落在哪个集合。同一缺陷还影响两处作用域：

| 位置 | 1.0.0 行为 | 1.0.1 修正 |
|---|---|---|
| `stats()` | 读全局默认集合 → 恒 0 | 两个集合分别读并求和 |
| `flush()` | 全局 `rebuildIndex()` 只重建默认集合，等于空操作 | 按集合分别 `rebuildIndex()` |
| `_ensureWarm()` | 全局 `warmupFuture` 不预热业务集合 | 按集合 `warmupFuture` |

同时「导入与索引」的范围选择改为从 `import_preset` 元数据恢复，不再每次回落「快速体验」。

**Q: 回答里的数字和表里对不上？**
优先看工具返回的 `样本量 n` 与 `时间范围`；模型被要求原样引用，若发现偏差，请在设置里把温度降到 0.1 并重试。

**Q: 构建"成功"但装到手机上闪退？**
检查 APK 内是否含 `lib/arm64-v8a/librag_engine_flutter.so`（`unzip -l app-release.apk | grep lib/`）。
若缺失，说明 cargokit 的 `pub get` 失败了：确认 `FLUTTER_ROOT` 已设置、Rust 宿主链接器可用，并删除
`build/rag_engine_flutter/build/build_tool/.dart_tool` 后重试。

**Q: 构建时报 `github.com` 连接失败或找不到 Rust 工具链？**
`mobile_rag_engine` 的原生库不是预编译产物，必须由 cargokit 调用本机 Rust 工具链编译。确认已安装 `rustup`
并存在可用的宿主链接器（MSVC 或 MinGW-w64），同时配置好 Android NDK 与 crates.io 代理。

---

## 10. Windows 桌面版

工程已包含 `windows/` 平台（窗口标题「医械智研」、跨平台 SQLite 适配），桌面端复用同一套数据层与 RAG 引擎。

### 前置条件（均需管理员权限，缺一不可）

| 依赖 | 用途 | 安装方式 |
|---|---|---|
| Visual Studio 2022 生成工具 + 「使用 C++ 的桌面开发」 | 编译 Flutter Windows runner 与 Rust DLL | `aka.ms/vs/17/release/vs_BuildTools.exe` |
| 开发人员模式（Developer Mode） | Flutter 含插件项目需要符号链接支持 | `start ms-settings:developers` |
| Inno Setup 6 | 仅制作安装包时需要 | `winget install JRSoftware.InnoSetup` |

### 方式一：GitHub Actions（推荐，无需本机管理员权限）

本机若无法安装上述组件，直接用流水线出包：

```text
.github/workflows/windows.yml
```

**为什么钉 `windows-2022` 而不用 `windows-latest`**

2026 年 6 月 GitHub 把 `windows-latest` / `windows-2025` 从 Visual Studio 2022（VS 17）迁移到 Visual Studio 2026（VS 18）。而 Flutter 3.35.3 在 `packages/flutter_tools/lib/src/windows/visual_studio.dart:185` 里**硬编码**了生成器映射：

```dart
17 => 'Visual Studio 17 2022',
_  => 'Visual Studio 16 2019',
```

镜像上没有 VS 17 之后，CMake 在 `project()` 处立即失败：

```text
CMake Error at CMakeLists.txt:3 (project):
  Generator "Visual Studio 17 2022" could not find any instance of Visual Studio.
```

**表现为构建步骤 2~3 秒即退出**，极易被误判为编译错误。因此 `runs-on: windows-2022`。若要迁回 `windows-latest`，需先把 Flutter 升级到支持 VS 18 生成器的版本。

**流水线的三处非默认设置**（都是踩过的坑）

| 设置 | 原因 |
|---|---|
| `runs-on: windows-2022` | 见上，VS 2026 迁移导致生成器失配 |
| 显式下载 Flutter，不用 `subosito/flutter-action` | 该 action 在 `windows-2022` 镜像上以退出码 127（命令未找到）失败 |
| `permissions: contents: write` | 默认 `GITHUB_TOKEN` 只读，发布 Release 会报 `Resource not accessible by integration` |

**第一步：推送工程**（仓库先在 GitHub 上建好，不要勾选初始化 README）

```powershell
powershell -ExecutionPolicy Bypass -File tools\push_to_github.ps1 `
  -Repo https://github.com/<你的账号>/medprice-rag.git `
  -UserName "<你的账号>" -UserEmail "<你的账号>@users.noreply.github.com"
```

脚本只做三件事：设仓库级提交身份 → 创建首个提交 → 推送 `main`。凭据由 Git Credential Manager 弹浏览器授权，不 force push、不删任何东西。

**第二步：触发构建**

仓库页面 **Actions → Windows 安装包 → Run workflow**，或推送 `v*` 标签自动出包并附到 Release。

- 产物为两个 Artifact：`medprice-windows-setup`（安装程序）与 `medprice-windows-portable`（解压即用的绿色版）。
- 流水线内含三道闸门：`flutter analyze`、`flutter test`、以及构建后校验 `medprice_rag.exe` / `onnxruntime.dll` / `rag_engine_flutter.dll` 三个文件是否齐全（缺任一即失败，避免打出"能装不能跑"的包）。

> 前提是把工程推到 GitHub，且 `assets/`（`model.onnx` 23 MB、`vectors.bin` 17 MB、`medical_devices.csv.gz` 7 MB）一并提交。`dist/`、`**/build/`、`.workbuddy/` 已在 `.gitignore` 中排除。

**为什么必须提交 `.gitattributes`**：本机 `core.autocrlf=true`，Git 会对"看起来像文本"的文件做换行转换。`vectors.bin` / `model.onnx` 一旦被转换会**静默损坏**——前者导致预置向量全部未命中（不报错，只是退化为现场推理），后者导致手机端 ONNX 会话初始化失败。`.gitattributes` 已把这些扩展名显式标记为 `binary`。

**脚本编码陷阱**：`.ps1` 与 `.iss` 必须存为 **UTF-8 带 BOM + CRLF**。Windows PowerShell 5.1 对无 BOM 的 `.ps1` 按 ANSI 解析，中文字符会被拆成非法多字节序列，引发"字符串缺少终止符""意外的标记 }"这类看似莫名其妙的语法错误；Inno Setup 对无 BOM 的 `.iss` 同样无法正确识别中文输出文件名。

### 方式二：本机构建

```bat
:: 一键构建（含环境自检），脚本位于 tools\build_windows.ps1
powershell -ExecutionPolicy Bypass -File tools\build_windows.ps1

:: 只出可执行目录，不做安装包
powershell -ExecutionPolicy Bypass -File tools\build_windows.ps1 -SkipInstaller
```

产物：

- 绿色目录：`build\windows\x64\runner\Release\`（含 `medprice_rag.exe`、`flutter_windows.dll`、`onnxruntime.dll`、`rag_engine_flutter.dll` 与 `data\`）
- 安装包：`dist\医械智研-1.0.0-windows-setup.exe`（Inno Setup，中文界面，默认按用户安装、无需管理员）

### 桌面端差异

- SQLite 走 `sqflite_common_ffi`（`lib/data/db_factory.dart` 按平台切换），数据库位于 `%APPDATA%\<app>\medprice.sqlite`。
- 本地模型服务可直接填 `http://127.0.0.1:11434/v1`（Ollama），无需 API Key。
- 向量资产与预置缓存完全复用；桌面 CPU 上导入更快。

> **本机环境说明**：本次开发机未能产出 Windows 安装包，被两项管理员级前置条件阻断——VS 生成工具安装器以静默模式运行返回**退出码 66**（无法提权，本机非管理员），以及 Flutter 报 `Building with plugins requires symlink support`（未开启开发者模式）。因此改用上面的 Actions 流水线出包；在具备上述条件的机器上走「方式二」同样可行。
