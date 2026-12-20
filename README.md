<div align="center">
  <img src="docs/images/sidenote.png" alt="Sidenote 砖红折页图标" width="96">
  <h1>Sidenote</h1>
  <p><strong>读到疑问，就讨论；读出理解，就温故。</strong></p>
  <p>一款以 PDF 为起点，把讨论与温故连在一起的 Mac 应用。</p>
  <p>macOS 15+　·　离线可用　·　本地书库　·　自选模型　·　Swift 源码可查</p>
  <p>
    <a href="#快速开始">快速开始</a> ·
    <a href="#本地优先">本地与源码</a> ·
    <a href="#温故如何选题">温故算法</a> ·
    <a href="#和其他工具怎么选">工具对比</a> ·
    <a href="#数据与模型">配置 AI</a> ·
    <a href="#开发与反馈">参与开发</a>
  </p>
</div>

## 和一本书讨论，再用温故记住它

阅读的时候，疑问可以在原文旁展开；读完之后，值得记住的理解可以变成问题，等下一次主动回想。Sidenote 把讨论和温故连在同一本书或论文中，让阅读不止停在划线。

### 讨论 · 在原文旁把疑问问透

选中一段文字发起讨论，围绕书中内容提问、继续追问；沿着回答中的页码回到原文核对。觉得有价值的问答，可以直接加入温故。

![打开书中讨论，回到引用页，并把问答加入温故](docs/images/discussion-review.gif)

### 温故 · 把理解变成下一次回想

把讨论中的问题和参考答案带进温故，也可以手动建题。复习时先试着回答，再展开参考答案、自评；需要时回到原文重读，而不只是重看高亮。

![温故时展开参考答案并回到原文](docs/images/review-loop.gif)

阅读、书内搜索、划线和笔记都留在书旁，为讨论与温故保留上下文。

## 本地优先

| 你关心的事 | Sidenote 怎么做 |
| --- | --- |
| **离线能用到哪一步？** | 从导入、划选、搜索、本机 OCR 到手动建题和温故，全程可离线完成。打开应用就能读，无需注册或填写 API Key。 |
| **换电脑后，笔记还能带走吗？** | 每本书对应一份 PDF 副本和一个可读的 JSON 文件。阅读进度、笔记、讨论和答题历史都保存在 Mac 上，复制书库即可备份。 |
| **书里的内容会发给谁？** | 你可以只用本地阅读功能，也可以连接本机运行的兼容模型。选用远程 AI 时，相关片段、对话或附图会发给你指定的服务。[查看发送范围](#数据与模型) |
| **为什么今天又练到这道题？** | 选题和排期由本地规则计算。上次自评、间隔天数和逾期情况都会影响下一轮，展开答案时还能看到每种自评对应的下次日期。 |

### 为什么计划开源

一本教材可能要读上几个月。我们希望读者能自己检查数据去向。

- 想知道一条笔记保存了哪些字段，可以从 [书库数据结构](Sources/Sidenote/Models.swift) 读起。
- 关心 AI 能看到多少原文，可以沿着 [问答请求](Sources/Sidenote/Harness.swift) 查看发出前的完整组装过程。
- 想复现某道题的排期，可以对照 [温故算法](Sources/Sidenote/ReviewHarness.swift) 和 [测试用例](Tests/SidenoteTests/SidenoteTests.swift)，在自己的 Mac 上运行验证。

## 快速开始

**运行环境**　macOS 15 或更高版本。预构建包面向 Apple 芯片 Mac，采用本地临时签名，未经 Apple 公证。

如果拿到的是 `Sidenote-macOS-arm64.zip`，解压后打开 `Sidenote.app`。

<details>
<summary>从 Swift 源码构建</summary>

在项目根目录执行以下命令。需要 Swift 工具链和 macOS SDK，开发环境使用 Swift 6.4.4。

```sh
./Scripts/build.sh
open dist/Sidenote.app
```

</details>

首次打开可跟随高亮引导练习，也可以直接进入书架。按 **⌘O** 导入 PDF，**⌘F** 搜索，**⇧⌘F** 切换专注阅读，**⌘L** 返回书架。

### 试试《山野观察笔记》第 6 页

1. **今天读到**「波长较短的蓝光比红光更容易被空气分子散射」。选中这句话，在页边问「为什么远处的山看起来是蓝色的？」
2. **明天再想**「同一片树林，近看是绿色，远看却偏蓝，为什么？」先用自己的话解释，再展开参考答案。
3. **卡住就回读**。点「需要重读」跳回第 6 页，也能打开当时的讨论。结束温故后，回到刚才读到的位置。

打开内置示例书就能体验这组讨论、笔记和题目，无需配置 API。

| 找到证据 | 隔天再想一次 |
| :---: | :---: |
| <img src="docs/images/search.png" width="320" alt="搜索蓝光，页码分布显示第 6、7 页命中，可定位原文或加入讨论"> | <img src="docs/images/review.png" width="320" alt="温故展开参考答案后，可打开原页、笔记和讨论，并选择自评等级"> |
| 搜索「蓝光」，对照两页原文，把需要的段落加入讨论。 | 先回想再展开答案。原页、笔记和当时的讨论都在题目旁。 |

- **阅读与标注**　划选文字，或框选公式和图表。笔记可以按章节或主题整理，点页码回到出处。扫描页可用本机 OCR，结果在本次打开期间参与搜索。
- **带着出处追问**　同一段可以有多条讨论。回答逐步显示，点引用跳回对应页。能匹配到原文时高亮相应行，定位有歧义时提示页级定位。
- **把过程画出来**　模型可以在回答中附上流程图或时序图。Sidenote 在本机绘制矢量图，支持捏合放大、平移和重置。保存完整回答时，图解一起进入笔记。

## 温故如何选题

**每轮最多五题，可以暂停。** 新题默认次日首次回想。每本书有自己的练习队列，优先安排到期、逾期、上次需要重读和预计容易忘记的题。连续两题来自同一页或同一笔记时，系统会优先考虑其他来源。

| 你的自评 | 下一次安排 |
| --- | --- |
| 想起来了 | 结合历史表现和实际间隔排期，最长 90 天。提前答对保留原日期 |
| 有点模糊 | 明天再练 |
| 需要重读 | 立即回到原文，明天再练 |

**点一次「智能出题」，模型生成一道题。** 本地算法先挑材料，考虑未练过的笔记、反复提问的页面、有引用的讨论，以及多次没记牢的旧题。旧题可以换成条件判断或应用题。普通文字题生成后自动加入，带有图片、OCR 或提取缺口标记的题目会先显示原图，供你校订。

排期使用自定义指数遗忘模型。每题单独记录稳定性与难度，最近 60 天的跨书自评会调整目标回忆率。模型调用负责生成题目和参考答案，掌握情况由你自评。具体权重和公式见 [ReviewHarness.swift](Sources/Sidenote/ReviewHarness.swift)。

## 和其他工具怎么选

如果你常在 Mac 上读一本长教材，希望**原页、追问和下次回想始终连在一起**，可以从 Sidenote 开始。尤其适合想自己选择模型、离线也能整理笔记和练习的读者。

| 工具 | 适合做什么 | Sidenote 的取舍 |
| --- | --- | --- |
| [RemNote](https://help.remnote.com/en/articles/6690975-learning-from-pdfs-and-files-with-the-remnote-reader) | 在 PDF 旁做笔记、创建闪卡，用图像遮挡练习 | 两者都能从阅读走到练习。Sidenote 以本机单本 PDF 为中心，用提问位置和历次自评挑选出题材料 |
| [Zotero](https://www.zotero.org/support/pdf_reader) | 将 PDF 批注整理成带回链和引文的笔记，用于论文写作 | Sidenote 的引用用于回读。想把某段记牢，可以从相关讨论直接建题 |
| [NotebookLM / Gemini Notebook](https://support.google.com/gemininotebook/answer/16164461?hl=en) | 汇集网页、PDF、音视频等来源，跨材料提问和生成学习指南 | Sidenote 默认在当前书内检索，读者可指定选段、附图和模型，随时回到原来的阅读位置 |
| [Anki](https://docs.ankiweb.net/manual/studying) | 管理卡组、配置学习步骤和复习间隔，使用 FSRS 等排期方案 | Sidenote 在阅读侧栏里完成短轮次自测，用三档自评安排下一次回想 |

## 数据与模型

**备份与恢复**　书库保存在 `~/Library/Application Support/Shiye/`，每次导入生成独立的 PDF 副本和 JSON 学习记录。退出应用后可整体复制此目录备份。书架移除的资料保留在「最近删除」，可恢复或移到系统废纸篓。

**连接 AI**　按 **⌘,** 打开设置，填写兼容 OpenAI Chat Completions 的接口地址、模型 ID 和 API Key，点「测试并保存」。最多保存五个命名模型，凭据存入 macOS 钥匙串。远端使用 HTTPS，本机回环地址支持 HTTP。连接测试验证文字响应，图片和公式转写需要视觉模型。

**发送范围**　发起 AI 操作时，所选服务会收到任务相关内容。问答可能包含问题、选段、阅读页和检索片段、所附学习记录、近期对话与较早的相关摘记。框选和附图会发送相应图像。处理敏感材料前，请核对所选服务及附件。

<details>
<summary>一次问答会读多少页？</summary>

首批最多 8 页，优先纳入选区、当前页和上轮引用。应用按问题范围与关键词覆盖判断是否补充，每批最多 8 页，合计最多 128 个不同页面的片段。资料准备好后请求一次模型。

输入预算为 36,000 token，使用本地 o200k_base 分词表估算。每张图片预留 2,048 token，消息格式预留 128 token。预算紧张时先缩短补充片段，再精简历史和当前页材料。服务端计数可能因模型而异。实现见 [Harness.swift](Sources/Sidenote/Harness.swift) 和 [ContextBudget.swift](Sources/Sidenote/ContextBudget.swift)。

</details>

## 开发与反馈

准备提交问题或参与开发，请先阅读[协作规则](CONTRIBUTING.md)。

| 目录 | 内容 |
| --- | --- |
| [Sources/Sidenote](Sources/Sidenote) | macOS 界面、PDF 阅读、讨论、检索和温故 |
| [Tests/SidenoteTests](Tests/SidenoteTests) | 回归测试 |
| [Resources](Resources) | 内置示例书、插画、图解引擎和分词表 |
| [Scripts](Scripts) | 构建、测试、模拟接口和资源生成脚本 |
| [docs/images](docs/images) | README 图标与界面截图 |

运行测试需要 Python 3。脚本使用临时书库和本机模拟服务，默认监听 `127.0.0.1:18762`。两个依赖额外 PDF 样本的测试默认跳过。

```sh
./Scripts/test.sh
```

复现问题时，请附上应用版本、macOS 版本、操作步骤、预期与实际结果。显示问题请注明屏幕和缩放档位。请使用可公开的 PDF 片段，遮去密钥和私人笔记。

随包资源包括 [Mermaid](Resources/Diagrams/README.txt) 和 [o200k_base 分词表](Resources/Tokenizer/README.md)。相关许可见 [Mermaid 许可](Resources/Diagrams/MERMAID-LICENSE)、[依赖声明](Resources/Diagrams/MERMAID-NOTICES) 和 [tiktoken 许可](Resources/Tokenizer/LICENSE)。
