<div align="center">
  <img src="assets/images/logo.png" alt="Logo" width="120" height="120" style="border-radius: 25%;">
  <h1>教务小助手</h1>
</div>
<div align="center">基于 Flutter 开发的山东体育学院教务系统数据查看APP，提供课表（支持自定义编辑、调课与更多快捷功能）、数字学生证（离线缓存）、考试与考前提醒、成绩、学业进度查询，以及智慧考勤签到、通知公告中心、教学评价辅助、桌面小组件、iOS 液态玻璃适配与多端运行能力。</div>
<div align="center">
  <p>
    <a href="https://github.com/Sdpei-CTCA/JWHelper/releases"><img src="https://img.shields.io/badge/version-1.5.5-blue" alt="Version"></a>
    <a href="https://github.com/Sdpei-CTCA/JWHelper/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-blue" alt="License"></a>
    <a href="https://flutter.dev"><img src="https://img.shields.io/badge/Flutter-3.44.0%2B-02569B?logo=flutter&logoColor=white" alt="Flutter"></a>
    <a href="https://dart.dev"><img src="https://img.shields.io/badge/Dart-%3E%3D3.12.0-0175C2?logo=dart&logoColor=white" alt="Dart"></a>
    <img src="https://img.shields.io/badge/platform-Android%20%7C%20iOS-lightgrey?logo=android&logoColor=white" alt="Platforms">
    <a href="https://github.com/Sdpei-CTCA/JWHelper/pulls"><img src="https://img.shields.io/badge/PRs-welcome-brightgreen" alt="PRs Welcome"></a>
  </p>
</div>

## 功能特性

- 极速冷启动与登录认证：启动阶段同步预水合主题、壁纸与缓存课表，从系统桌面点击即可瞬间进入主界面；支持教务系统账号登录、记住密码、自动登录、验证码处理，会话过期（`logintimeout`）时尝试静默重登，失败再引导回登录页。
- 课表查询与编辑：支持列表视图和网格视图两种课表展示模式，按日期查看课程，支持刷新和本地缓存；区分「本学期未发布课表」与「保留本地课表」两种空课表状态。支持单周调课、删除单次课，以及新增/编辑/删除自定义课程（带时段冲突检测）；编辑后自动进入本地模式不再被教务覆盖，并同步更新课前提醒与桌面小组件，可在「设置与关于」中随时恢复教务原始课表。
- 课表更多功能与数字学生证：课表右下角提供半透明悬浮「更多功能」按钮（编辑模式下自动隐藏，自动避让底部导航栏），点击后以按钮为中心向左上方扇形展开功能菜单。首个功能为「数字学生证」，复用智慧山体统一认证用户态（`CTTICKET` / `APPCTTICKET`）免登录直达官方 H5，并自动将渲染后的页面样式与证件照内联保存为本地离线快照，弱网或断网时也能直接秒开出示。
- 课表外观自定义：按「效果预览 / 课表壁纸 / 透明与层级 / 主题配色 / 首页通知入口」分组排版。内置零依赖 MMCQ 算法精准提取壁纸主题配色，选定壁纸自动持久化至应用支持目录避免被清缓存误删；支持调整壁纸淡化程度与位置、独立调节列表/网格课程卡片透明度、课表页标题栏与底部导航栏不透明度（默认 90%，支持 0%–100% 透明延伸全屏壁纸），以及**课表更多按钮的大小（36–64 dp）与不透明度（15%–100%）**并实时预览。内置春/夏/秋/冬四季主题与经典白/黑六套默认配色方案。
- 全局主题配色与 iOS 液态玻璃：壁纸提取的主色、辅色、点缀色会自动应用到全局 UI 元素并分别适配浅色/深色模式对比度；iOS / macOS 平台适配原生风格液态玻璃悬浮底栏、顶栏与弹窗；全应用采用零依赖 GPU 合成动效库（`AppMotion`）提供平滑入场、切页、按压微缩、骨架流光与单次计数动画。
- 考试安排与考试提醒：支持学期、考试批次、校区筛选；考试周默认进入考试页，小组件同步展示考试信息。新增**考试本地提醒**（独立通知渠道，在考前一天 20:00 与开考前 30 分钟提醒），点击通知直达考试页，支持在设置中单独开关与自检。
- 成绩查询：支持按学期筛选成绩并读取缓存；空数据时支持下拉刷新与「刷新」按钮，有数据时移除顶部重复加载条。
- 学业进度：展示培养方案完成度、学分信息和课程明细（总览数字与进度条采用单次播放动画，上下滚动不重复触发）。
- 智慧考勤签到：底部「考勤」标签页内直接是智慧考勤页面（应用内网页版），可完成上课签到、下课签退、到场签到（含人脸活体）与考勤统计查询。使用「智慧山体」统一认证账号，与教务账号相互独立；首次使用需填写学号与密码，之后可在「设置与关于 → 智慧考勤账号」中修改或清除。
- 教学评价辅助：检测未完成评价并提供手动评教入口；文字题至少输入 10 个字符方可提交。
- 通知公告与校历：标题栏入口 + 未读角标，聚合同一登录态下的学校信息发布平台通知。支持未读标记、置顶标识、正文图片内嵌渲染、下拉刷新与离线缓存；新通知提醒支持「打开 App 时检查」与「后台轮询」两种方式。数据直接取平台 JSON 接口，正文按「文字 / 图片」顺序原生排版，复杂排版或附件可一键切到内嵌网页原文。公告页标题栏提供「校历」胶囊按钮，点击可查看学校融合门户发布的各学期校历列表与高清校历图片（支持缩放与导出查看）。
- 通知性能优化与安卓厂商适配：本地通知采用时区库懒加载、排程指纹增量跳过与并发批处理；自检面板自动识别小米/红米、华为、荣耀、OPPO/一加/真我、vivo/iQOO、三星、魅族等主流安卓机型，提供精确闹钟、省电白名单、自启动直达设置与一键测试推送。
- 后台轮询：基于 WorkManager 的周期任务，可分别开关「通知后台轮询」与「课程提醒后台轮询」，在「设置与关于」里配置；后者会定期续排未来两周的课前提醒。
- 离线模式与缓存管理：网络异常时优先读取本地缓存数据；「设置与关于」提供「清理网页与临时缓存」入口与 7 天过期临时文件自动修剪，清理时严格保护壁纸、数字学生证缓存、登录态与课表数据。
- 小组件支持：Android / iOS 桌面小组件同步「今日课表」与「学业进度」。Android 小组件支持浅色/深色自动适配、「上课中」实时进度提示、晚间自动预览明日课程、手动一键刷新与单闹钟链式省电调度；iOS 小组件适配液态玻璃材质、精确周次过滤与学分进度条，支持点击直达 App 对应页面。
- 动态导航 URL：登录后拉取教务 `BuildMenu` 解析成绩/进度/考试/评教等业务地址，失败时回退 `Config` 常量。
- 更新检查：使用 GitHub Releases 作为唯一更新源，并自动通过最新 `gh-proxy`（`https://gh-proxy.org/`，备用 `https://gh-proxy.com/`）加速检查与 APK 下载；检测到新版本时在课表页底部显示浮动更新提示卡片，点击即可查看更新说明并下载。
- 轻量安装包：内置零依赖 RSA-PKCS1 加密、MMCQ 取色、Markdown 渲染与动效库，配合 R8 混淆、资源裁切与分 ABI 打包，`arm64-v8a` Release APK 精简至约 **9.9 MB**。
- 主题切换：支持浅色、深色和跟随系统三种外观模式。
- 多包共存：Android Debug 包使用 `.dev` 后缀与独立应用名，可与 Release 包同时安装。

## 界面结构

应用直接进入课表页面（利用缓存），课表页标题栏与底部导航栏支持自定义不透明度（默认 90%，可调为全透明延伸壁纸），包含五个主标签页：

- 课表（支持列表/网格视图切换，网格模式下周选择器集成在标题栏；右下角提供半透明「更多功能」悬浮按钮，朝左上方扇形展开「数字学生证」等快捷功能）
- 考勤（智慧考勤页面，应用内网页版；未配置账号时先展示绑定表单）
- 考试
- 成绩
- 进度

应用层统一处理以下流程：

- 启动前同步预水合（主题 / 壁纸 / 课表缓存）+ 后台自动登录
- 会话过期检测与静默重登（`SessionExpiredCoordinator`）
- 教学评价状态检测
- 小组件点击跳转（`jwhelper://schedule|exam|progress|attendance`）
- 课前提醒通知点击跳转（点通知直接进入考勤页，冷启动同样生效）
- 考试提醒通知点击跳转（点通知直接切到考试页，冷启动同样生效）
- 新通知提醒点击跳转（点通知直接打开通知中心，冷启动同样生效）
- 版本更新浮动提示
- 设置与关于页面（按「外观与显示 / 课表与校园 / 通知与提醒 / 账号管理 / 关于与反馈」清晰分组，含课表外观自定义、主题切换、校区选择、恢复教务课表、桌面小组件权限、课前提醒开关、**考试提醒开关**、**后台轮询开关**、厂商保活与提醒自检、**智慧考勤账号**、清理网页与临时缓存、更新检查、退出登录等）

## 技术实现

### 状态管理

项目使用 Provider。全局数据集中在 DataProvider 中，并通过按领域拆分的 mixin 管理不同模块的数据加载逻辑。主题由 ThemeProvider 和 WallpaperProvider 协同管理。

### 网络层

项目使用 Dio 统一请求，通过 CookieJar 维护会话。登录后会并行拉取 `BuildMenu` 菜单树，由 `JwEndpointResolver` 解析各业务模块页面与 Handler 地址；拉取失败时回退 `Config` 中的固定 URL。部分数据仍来自教务系统 HTML 或接口解析，因此当上游页面结构发生变化时，需要同步调整解析逻辑。

当接口返回 `logintimeout` 时，`ApiClient` 会触发全局会话过期处理，优先尝试保留密码的静默重登。

### 缓存策略

- 成绩、课表、进度、考试信息使用 SharedPreferences 做本地缓存，并在应用入口（`main.dart`）同步预水合课表、主题与壁纸配置以实现首帧直达。
- 课表壁纸文件自动复制持久化至 `ApplicationSupport/wallpaper/`，壁纸路径、提取配色、顶底栏与卡片透明度、课表更多按钮大小与透明度持久化到 SharedPreferences，清理临时缓存时自动跳过保护。
- 数字学生证离线快照（内联样式与图片的自包含 HTML）独立保存至 `ApplicationSupport/student_card/`，不占用冷启动内存且不受临时缓存清理影响。
- 网络失败时优先回退到缓存；切换账号时会清空当前内存态与对应缓存。

### 项目分层

当前 lib 目录采用分层结构：

```text
lib/
├── app/               # 应用层：首页、协调器、全局状态、用例、存储清理、更新服务
├── core/              # 基础层：配置与异常定义
├── features/          # 功能模块：auth / attendance / schedule / student_card / exam / grades / progress / evaluation / notice / navigation
├── infrastructure/    # 基础设施：网络客户端、通知（课前/考试/公告）、平台小组件与厂商权限检测
├── shared/            # 共享能力：主题管理、MMCQ 取色、iOS 液态玻璃组件、GPU 动效库（AppMotion）
└── main.dart          # 应用入口（冷启动同步预水合）
```

## 环境要求

- Flutter SDK：3.44.0+（CI 钉定 `3.47.5`）
- Dart SDK：>= 3.12.0 < 4.0.0
- Android 开发：Android Studio 或可用 Android SDK，另需 **JDK 17**（AGP 9 的最低要求）
- Android 构建链：**Gradle 9.3.1 / AGP 9.1.0 / Kotlin 2.4.0**（与 Flutter 3.47 模板一致；低于这套版本时 `flutter build` 会给出「soon be dropped」预警，下个 Flutter 稳定版将直接构建失败）
- iOS 开发：macOS + Xcode
- Windows 桌面开发：Visual Studio C++ 桌面组件

建议先执行：

```bash
flutter doctor
```

## 快速开始

### 1. 获取代码

```bash
git clone https://github.com/Sdpei-CTCA/JWHelper.git
cd JWHelper
```

### 2. 安装依赖

```bash
flutter pub get
```

### 3. 运行项目

```bash
flutter run
```

常用运行方式：

```bash
# 指定 Android 设备
flutter run -d <device-id>

# 指定 Windows
flutter run -d windows

# 指定 Web
flutter run -d chrome
```

## 构建说明

### Android

```bash
# 调试构建
flutter build apk --debug

# Release APK
flutter build apk --release

# 按 ABI 拆分
flutter build apk --release --split-per-abi --obfuscate --split-debug-info=./debug-info

# App Bundle
flutter build appbundle --release
```

产物目录：

- build/app/outputs/flutter-apk/
- build/app/outputs/bundle/

### iOS

```bash
# Release 构建
flutter build ios --release

# 不签名构建
flutter build ios --release --no-codesign
```

如需手动打包 ipa，可在生成 Runner.app 后自行封装 Payload 目录。

### Windows

```bash
flutter build windows --release
```

## CI / 自动发布

仓库包含 GitHub Actions 工作流 `.github/workflows/build-on-push.yml`：

- **触发**：
  - **Pull Request → `main`**：只运行 `flutter test`，不构建、不发布，用于快速校验
  - **push → `main`**：完整流程（测试 → 构建 → 发布）
  - **手动运行（`workflow_dispatch`）**：可在 Actions 页针对任意分支触发并执行完整构建；
    由于发布条件绑定默认分支，在非 `main` 分支上手动运行不会产生 Release
  - 三种触发都带路径过滤：若某次改动**只**涉及 `**.md`、`LICENSE`、`.gitignore`、
    `.gitattributes`、`env.sample` 或 `.github/**`，整条流水线会被跳过。
    因此**改动 workflow 自身不会自动触发构建**，需要用上面的手动运行来验证
- **流程**：`flutter test`（未通过则不进入构建）→ 构建 Android Release APK 与 iOS 未签名 ipa
  （构建仅在 push 到 `main` 或手动运行时执行）
- **Flutter 版本**：钉定为 `3.47.5`，由工作流顶部的 `env.FLUTTER_VERSION` 单点控制。项目依赖
  Dart 3.11 下限，Android 侧还带着与 KGP 版本相关的 `kotlin.incremental=false`，浮动 channel
  会让 CI 与本地静默漂移。升级时只改这一处，并同步本地 SDK 与 `pubspec.lock`。
- **构建命令**：
  - Android：`flutter build apk --release --obfuscate --split-debug-info=./debug-info --split-per-abi`
  - iOS：`flutter build ios --release --no-codesign --obfuscate --split-debug-info=./debug-info-ios`，随后封装为 Payload ipa
- **产物**：
  - `app-arm64-v8a-release.apk`、`app-armeabi-v7a-release.apk`、`app-x86_64-release.apk`
  - 每个 APK 附同名 `.sha1` 校验文件
  - `JWHelper-<版本>-nosign.ipa`（未签名，需自行签名后安装）
  - 混淆符号表 `debug-info-<run_number>`（保留 90 天，用于还原混淆后的堆栈）
- **发布**：仅当推送到默认分支时创建 Pre-release，标签为 `pr<编号>-YYYY-MM-DD`（北京时间）。
  编号取自该提交所属的 PR：先从合并提交标题解析，squash / rebase 合并再问一次 API，
  直接推送到默认分支时取不到编号，标签只用日期。同名标签会更新并替换旧资产。
  该 Pre-release 为 `prerelease: true` 且 `makeLatest: false`，
  因此不会成为 GitHub 的 Latest，**也不会被 App 内的更新检查识别为可用更新**。
- **并发**：同一分支上连续推送时，新运行会取消先前的未完成运行，只保留最后一次；但默认分支
  上的运行不会被取消，以免中断已经进行到一半的发布。

> Android 产物沿用 Flutter 的默认命名。App 内的更新检查是按文件名里的 ABI 关键字
> （`arm64-v8a` / `armeabi-v7a` / `x86_64`）挑选对应架构的 APK 的，因此重命名时
> 必须保留 ABI 片段，否则会下载到错误架构的安装包。

可选在仓库 Secrets 中配置 Android 签名（`ANDROID_KEYSTORE_BASE64`、`ANDROID_KEY_ALIAS`、
`ANDROID_KEY_PASSWORD`、`ANDROID_STORE_PASSWORD`）；未配置时使用调试签名。

## 常用开发命令

```bash
# 静态检查
flutter analyze lib

# 运行测试
flutter test

# 清理构建缓存
flutter clean
```

## 使用说明

### 启动优化

应用采用「冷启动同步预水合 + 缓存优先」启动策略：

1. `main()` 阶段即完成一次 `SharedPreferences` 读取，同步水合主题、壁纸配色、课表视图模式与已缓存课表，同时跳过同步拉取 Keystore，首帧即可直接渲染完整课表界面。
2. 自动登录与次级 Tab 缓存加载延后至首帧绘制后异步执行，底部显示浮动状态提示（正在自动登录…）。
3. 登录成功后静默刷新在线数据；失败时显示重试提示卡片。

### 登录

- 首次使用需输入学号和密码登录。
- 如系统要求验证码，界面会自动展示验证码输入与刷新区域。
- 支持记住密码和自动登录，后续打开 App 自动进入课表。

### 离线模式

当网络失败且本地存在历史缓存时，应用会尝试进入离线模式，允许继续查看部分数据。

### 课表编辑与调课

- **单周调课 / 删课**：支持将某一周的某一次课调整至目标教学周、星期和节次（仅影响该次课，自动检测目标时段是否冲突），或仅删除当周的这一次课。
- **自定义课程**：支持新增、修改、删除课程（自定义名称、教师、教室、星期、节次与单双周/自定义周次）。
- **本地模式与恢复**：任意一次课表编辑都会持久化到本地缓存并进入「本地模式」，此后不再自动从教务覆盖你的修改；如需同步最新教务课表，可在「设置与关于」中手动选择恢复教务课表（恢复失败时会保留当前本地课表）。
- **联动更新**：课表编辑或恢复后，会自动重新同步未来两周的课前提醒与桌面小组件数据。

### 课表外观自定义

在「设置与关于 → 课表外观自定义」中，页面按顶部实时预览与四个功能卡片分组：

- **课表壁纸**：从相册选择壁纸作为课表背景、清除壁纸、调节壁纸淡化程度（数值越大壁纸越淡）与显示位置（上下左右微调及居中重置）
- **透明与层级**：独立调节课表页「标题栏」与「底部导航栏」不透明度（默认 90%，0%–100% 可调，课表背景可延伸至顶底栏下方）、列表/网格两种模式的课程卡片不透明度，以及**课表更多按钮**的大小（36–64 dp）与不透明度（15%–100%，带实时缩略预览）
- **主题配色**：查看当前主色/辅色/点缀色、恢复壁纸提取原色，或选择六套预设主题（春·新绿、夏·盛夏、秋·金秋、冬·雪境、经典白、经典黑）
- **首页通知入口**：预览并切换「铃铛 + 公告」胶囊与「仅铃铛」形态及填充风格
- 顶部双布局预览框会同步实时展示壁纸、透明顶底栏与卡片效果

### 课表更多功能与数字学生证

课表右下角内置半透明悬浮「更多功能」按钮（点击以按钮为圆心朝左上方扇形弹出菜单，按钮大小与不透明度可在「课表外观自定义」中调整）：

- **数字学生证**：点击即可访问 `https://static.sdpei.edu.cn/h5/#/pages/application/urgent-report/student-card`，自动复用已保存的「智慧山体」统一认证凭据（`CTTICKET` / `APPCTTICKET`）免登录进入；若旧票据过期或缺失，会自动静默重登一次。
- **离线缓存秒开**：首次成功加载学生证页面后，会自动将样式与证件照片内联为自包含离线快照保存至本地；此后进入或处于无网/弱网环境时可直接秒开缓存展示，点击右上角刷新按钮即可在线拉取并更新缓存。

### 教学评价提醒

如果教务系统检测到未完成教学评价，应用会弹出提醒。你可以：

- 直接跳转网页评价
- 打开应用内手动评教页面（文字题需至少 10 字）

### 智慧考勤签到

底部导航栏的「考勤」标签页即智慧考勤（应用内网页版），功能（上课签到、下课签退、到场签到的人脸活体、考勤统计与异常明细）都由学校官方页面提供。

- **首次使用**：进入标签页会先要求填写「智慧山体」统一认证的学号与密码（与教务系统账号相互独立）。保存时会立即校验一次登录，**校验通过才会进入考勤页面**；不通过会停在表单并给出原因。凭据一旦保存，之后重新打开 App 会直接进入考勤页，不需要再填一次。
- **图形验证码**：密码连续输错后，统一认证会要求输入图形验证码（4 位）。此时表单会自动多出验证码输入框与图片，点图片可换一张；校验通过后自动用已保存的账号密码完成登录。验证码是一次性的，无法保存下来复用。
- **账号修改**：在「设置与关于 → 智慧考勤账号」中可修改学号密码，弹窗内也提供「清除账号」。**密码与登录令牌都保存在系统加密存储中**（Android 走 Keystore 支撑的 EncryptedSharedPreferences，iOS 走 Keychain），只有学号这类非敏感信息留在 SharedPreferences；退出教务登录不会清除考勤账号。
- **免登录进入**：进入标签页时会用已保存账号换取统一认证令牌，并把它写入 Cookie 与 Web Storage，尽量直接进入考勤页面而无需再登录一次。
- **标题栏按钮**：重新加载、重新登录（令牌失效时使用）、智慧考勤账号（直接改绑）、用浏览器打开（相机或长页面在 WebView 里不顺手时的退路）都放在首页标题栏那一行，仅在进入过考勤页后显示。
- **切换标签不重载**：考勤页在首次打开后会常驻（切走时只是隐藏），切到课表/成绩等再回来不会重新加载网页。
- **定位权限**：签到与签退需要上报当前位置，首次在网页里发起定位时系统会询问定位权限，允许后即可正常签到；若之前拒绝过，页面会提示并在提示条上提供「去设置」。
- **从上课提醒进入**：课前提醒通知的正文会提示「点击可进入考勤签到」，点击通知直接切到考勤页（应用没在运行时点击通知冷启动也生效）。
- **令牌自愈**：缓存的统一认证令牌失效时，进入页面会用已保存的密码自动重新登录一次；仍失败则只在网页版上方提示，网页内自身仍可登录。
- **桌面端**：Windows / Linux 没有可用的应用内 WebView（`webview_flutter` 只覆盖 Android/iOS/macOS），考勤页会直接给出「用浏览器打开」入口，而不是报错；签到与统计功能在浏览器里一致。
- **统计**：出勤率、异常次数与异常明细都在官方页面的「考勤统计」里查看。

### 通知公告与校历

标题栏右侧入口进入（考勤页不显示，避免和考勤操作按钮挤在一起），未读数以角标提示。

- **登录态**：复用「智慧山体」统一认证，与智慧考勤同一套票据。**没有绑定智慧考勤账号时，通知页和校历页都会引导去绑定**——通知平台与融合门户校历均受统一认证网关保护。
- **数据来源**：通知直接调用信息发布平台接口 `GET /info/getInfoAllIndex`（列表）与 `GET /info/getInfoById?id=<ms_id>`（详情）；校历在公告页标题栏点击「校历」胶囊进入，调用融合门户 `POST /MergePortal/query/getSchoolCalendarList` 获取各学期校历。首次请求前会分别先访问 `index.jsp` / `MergePortal/html/query.html` 换取会话 Cookie。
- **校历查看**：校历列表按学校门户顺序展示各学期校历，点击任一学期进入校历图片查看器（同时兼容外链图片与内联 Base64 图片），支持双指缩放、双击放大/还原、重新加载、导出到其他应用打开及门户网页版兜底。
- **列表**：保持平台原顺序（置顶在前，接口 `tjlevel > 0` 的显示置顶标识），显示标题、发布部门与日期，带附件的显示回形针；未读项带圆点并加粗。支持下拉刷新；断网时展示上次缓存并在顶部提示。
- **详情**：把接口返回的正文 HTML 片段按「文字 / 图片」顺序切成块渲染，图片带登录态下载后内嵌显示，点击可全屏放大；需要下载附件时，用内嵌网页打开原文（同样会注入统一认证票据）。
- **入口样式**：标题栏入口支持「铃铛 + 公告」胶囊与「仅铃铛」两种形态，胶囊还可选浅色描边或主题色实心，在「课表外观自定义 → 通知入口样式」里切换。
- **附件**：点附件会用当前登录态直接下载到本地缓存，再交给系统查看器打开；拿不到文件时才回退到内嵌网页版。
- **提醒**：两条路可同时开——打开 App / 回前台时各检查一次（20 分钟内不重复）；或在设置里打开「通知后台轮询」，由系统约每小时检查一次。发现新通知时弹一条聚合提醒，**一天最多一次**；首次安装只记录不提醒。可在通知页「更多 → 通知设置」里关闭提醒本身。
- **提醒自检与厂商保活**：「设置与关于 → 通知与提醒自检」会识别当前安卓机型（小米/红米、华为、荣耀、OPPO/一加/真我、vivo/iQOO、三星、魅族），列出通知权限、精确闹钟权限、省电白名单、自启动直达路径、课前与考试提醒开关、已排条数与下一条时间，并提供一键测试推送，收不到提醒时先看这里。
- **不是推送**：后台轮询只是「定时去问一次」，由系统调度，实际间隔可能被拉长（国产 ROM 的省电策略尤其明显），iOS 的 `BGAppRefreshTask` 也不保证按时执行。App 被系统彻底杀掉或用户手动强停后不会运行。真正的实时推送需要服务端 + 厂商通道，本项目不含服务端，故未实现。

### 桌面小组件

在「设置与关于 → 桌面小组件」中可查看：

- 添加「今日课表」「学业进度 / 绩点与学分」小组件的方式
- **闹钟**（精确闹钟，`SCHEDULE_EXACT_ALARM`）、**通知（提醒）**（`POST_NOTIFICATIONS`）与**省电白名单**权限状态
- 各主流安卓厂商（小米/红米、华为、荣耀、OPPO、vivo、三星、魅族）的**自启动 / 后台保活**直达引导

小组件数据在打开 App 并加载课表 / 进度后自动同步；Android 课表小组件支持浅色/深色自动适配、实时「上课中」高亮、明日课程预览、右上角手动刷新与单闹钟链式刷新，iOS 小组件适配液态玻璃材质与精确周次展示。

## 注意事项

- 本项目依赖教务系统当前页面结构和接口行为。如果上游 HTML 或接口字段变更，相关解析逻辑需要同步更新。
- 智慧考勤页面来自独立服务 `qdxt.sdpei.edu.cn`，数字学生证来自智慧山体 H5 门户 `static.sdpei.edu.cn/h5/`，其地址与统一认证客户端信息（`clientId`、`appname` 等）分别维护在 `lib/features/attendance/` 与 `lib/features/student_card/` 下，学校侧变更时需要同步修改。
- 通知公告来自 `pubinfo.sdpei.edu.cn`（信息发布平台），校历来自 `pubfilestor.sdpei.edu.cn/MergePortal`（学校融合门户）。两站均由统一认证网关保护，App 复用智慧考勤换来的 `CTTICKET` / `APPCTTICKET` 访问；票据不被接受时需要在通知/校历页重新绑定或登录。通知接口集中在 `lib/features/notice/data/notice_parser.dart` 与 `pubinfo_notice_source.dart`，校历接口集中在 `school_calendar_parser.dart` 与 `merge_portal_calendar_source.dart`，平台改版时通常只需调整对应文件。
- 「新通知」是本地提醒而不是推送：后台轮询由 WorkManager（Android）/ BGTaskScheduler（iOS）调度，频率与时机由系统决定，可能被显著延后；App 被强停后不运行。真推送需要自建服务端并接入厂商通道 / APNs，本项目不含服务端，故未实现。
- 后台轮询相关配置：Android 由 WorkManager 自动合并清单，无需额外权限；iOS 需要在 `Info.plist` 的 `BGTaskSchedulerPermittedIdentifiers` 中登记 `edu.sdpei.JWSystem.backgroundSync`（已加），并把 `UIBackgroundModes` 设为 `fetch` / `processing`。周期任务标识集中在 `lib/app/background/background_sync.dart`，改名时两处要同步改。
- 应用内网页版需要放行网页的定位与摄像头请求，这两项都依赖平台实现：
  - **定位**：签到/签退要上报位置，网页里的 `navigator.geolocation` 只有在宿主 App 获得定位授权后才会返回坐标。Android 的 WebView 默认拒绝该请求，应用会在网页发起定位时申请系统权限再放行（`ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION` 已声明）；iOS 交给系统弹窗（已声明 `NSLocationWhenInUseUsageDescription`）。若被永久拒绝，页面会提示并在提示条上提供「去设置」。
  - **相机**：到场签到的人脸活体需要相机。Android 同样由应用申请系统权限后放行（`CAMERA` 已声明）；iOS 交给系统弹窗（已声明 `NSCameraUsageDescription`）。若个别机型仍无法调起相机，请用网页版顶部的「用浏览器打开」。
- Web 端可能受浏览器跨域限制影响，部分登录或数据请求能力不如原生端稳定。
- Android 构建链已升级到 **Gradle 9.3.1 / AGP 9.1.0 / Kotlin 2.4.0**（JDK 17）。`android/gradle.properties` 中保留了两条 Flutter 迁移器写入的兼容开关（`android.newDsl=false`、`android.builtInKotlin=false`），即 AGP 9 的「内置 Kotlin」尚未启用；`device_info_plus`、`flutter_timezone`、`home_widget`、`package_info_plus`、`shared_preferences_android`、`webview_flutter_android`、`workmanager_android` 目前仍自行应用 Kotlin Gradle Plugin，**未来版本的 Flutter 会拒绝构建这类插件**，需等它们升级后再切到内置 Kotlin。
- `gradle.properties` 里的 `kotlin.incremental=false` 是刻意保留：依赖插件的 Kotlin 源码在 pub 缓存（与应用不在同一磁盘/根目录），而构建目录被 Flutter 重定位，Kotlin 增量编译缓存无法计算相对路径，Kotlin 2.4 起会直接导致编译失败。
- 小组件能力依赖平台插件实现，优先在 Android/iOS 真机验证；Android 12+ 需单独授予「闹钟和提醒」权限。
- MaterialIcons tree-shaken 构建提示通常属于正常优化，不是错误。

## 故障排查

### 运行后界面异常

优先尝试：

```bash
flutter clean
flutter pub get
flutter run
```

### Android 调试包表现异常

如果热重载后界面异常但完整重编译恢复，通常属于调试增量产物或缓存问题，可重新安装 debug 包验证。

### analyze 有提示

先执行：

```bash
flutter analyze lib
```

当前项目常见的是样式优化级别提示，不一定是功能性错误。

## 校园接口配置（编译期注入）

为保护校方接口与客户端标识，项目将所有校园域名、SSO `client_id` 与馆藏代码抽离至编译期配置（[campus_config.example.json](campus_config.example.json)）：

1. 复制 `campus_config.example.json` 为 `campus_config.json`（已加入 `.gitignore`，不会提交到 Git）并填入对应校园接口参数；
2. 本地运行或打包时通过 `--dart-define-from-file=campus_config.json` 注入：

```bash
flutter run --dart-define-from-file=campus_config.json
flutter build apk --release --obfuscate --split-debug-info=./debug-info --split-per-abi --dart-define-from-file=campus_config.json
```

3. GitHub Actions 发布时可在仓库 Secrets 中配置 `CAMPUS_CONFIG_JSON`，工作流会自动注入并生成 `.sha256` 校验文件供客户端验证安装包完整性。

## 开源免责声明与合规边界

- **非官方身份**：本项目为第三方开源学习与校园效率工具，**并非山东体育学院或任何高校/教务厂商官方应用**。
- **数据流向**：应用不包含自建后端服务器，用户账号凭据仅在设备本地加密存储，并直接向用户配置的校园官方 HTTPS 接口发起请求。
- **禁止滥用**：本项目仅供个人日常查询与正常校园事务使用；离线数字学生证快照仅供无网应急参考，请遵守现场核验规定。**严禁任何个人或组织将本代码及其二次修改版本用于代签、虚拟定位、自动刷接口、撞库或破坏校园系统正常运行**，由此引发的一切责任与后果均由使用者或二次修改者自行承担。

## 许可证与来源说明

本项目核心思路与部分业务逻辑参考以下项目：

- 原项目：https://github.com/Chendayday-2005/JiaoWuXiTong
- 原作者：Chendayday-2005

当前项目遵循 GPL-3.0 许可证，详见 LICENSE。
