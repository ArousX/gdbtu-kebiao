<div align="center">
  <img src="assets/icon/app_icon.png" alt="GClass 课刻" width="88" height="88" />
  <h1>GClass 课刻（广工商极速课表）</h1>
  <p>专为广东工商职业技术大学（GDBTU）学生打造的极速离线课表 App</p>
  <p>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0-blue.svg" alt="License: GPL-3.0" /></a>
    <img src="https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white" alt="Flutter" />
    <img src="https://img.shields.io/badge/Platform-Android%207.0%2B-3DDC84?logo=android&logoColor=white" alt="Android 7.0+" />
    <a href="https://arousx.fun/kebiao/"><img src="https://img.shields.io/badge/Official-Download%20Page-10B981" alt="Download" /></a>
  </p>
</div>

---

**GClass 课刻** 的核心理念很简单：**首次登录教务系统同步一次整学期课表与校历，之后纯本地离线秒开**——不弹窗、无广告、不上传个人账号与课表隐私，支持星湖 / 大旺双校区作息与桌面小组件。

> 官方下载页：https://arousx.fun/kebiao/

## 核心特性

- **全自动课表同步**：内置 WebView 登录学校统一身份认证（WebVPN + CAS），登录成功后自动跳转教务电脑端、识别当前教学周与开学日，一次性抓取整学期全部课程（自动处理单双周、4 节连堂去重与无固定时间公选课）；支持可选 Android Keystore 本地加密记住学号密码以快速重登。
- **考试安排与倒计时**：一键直连同步本学期各轮次（补考 / 期末考）考试安排，本地离线展示开考倒计时、校区考场与座位号，并在整周视图标注考试日程。
- **星湖 / 大旺双校区与自定义作息**：内置星湖校区（`08:00` 首节）与大旺校区（`08:15` 首节）完整作息表，首次导入即可选择校区，也支持逐节自定义上下课时间并一键恢复校区默认。
- **今日优先 + 整周网格**：启动直达「今日课程」与下一节倒计时，当天课程结束后自动预告明日课表；底部一键切换整周课程网格。
- **原生桌面小组件与课前提醒**：提供 Android 2×2「下一节课」与 4×2「今日课表」原生小组件（实时算课 + 跨节/跨天卡点刷新），支持系统日历写入与本地课前闹钟提醒；切换校区或修改作息后自动同步刷新。
- **手动加课与无损刷新**：支持手动新增课程/蹭课、微调临时教室、隐藏课程；重新同步教务课表时保留手动编辑项并智能提示冲突。
- **轻量规则热更新、安全校验与匿名反馈**：仅从白名单 `arousx.fun/kebiao/` 拉取公开作息、解析规则与带 SHA-256 校验的应用更新（内置本地兜底，断网照常运行）；支持首页轻量公告与匿名双向意见反馈，作者回复可在 App「我的记录」中直接查看。

## 隐私与安全承诺

1. **账号与课表 100% 纯本地存储**：同学在内置 WebView 中直接访问学校官方教务系统，学号、密码、Cookie 与解析后的课表数据**全部保存在手机本地**，绝不上传至任何第三方或作者服务器。
2. **客户端零敏感密钥**：APK 内不包含任何后端管理凭据或私有密钥，所有远程交互仅限公开只读配置文件（`config.json` / `parser.js` / `release.json`）及用户主动触发的匿名反馈接口。
3. **代码完全公开可审计**：本项目全部客户端源码开源，欢迎任意同学或开发者审查网络请求与数据流向。

## 下载与安装

- **推荐方式**：直接访问官网下载已签名的正式版 APK → https://arousx.fun/kebiao/
- **关于 iOS 版本**：仓库中包含 WidgetKit 参考代码，但因 Apple Developer 开发者账号年费与 App Store 审核成本原因，目前暂未提供正式签名上架的 iOS 安装包。如你拥有 macOS 与 Apple 开发者签名环境，可自行拉取源码编译自签安装。

## 项目结构

```text
gdbtu-kebiao/
├── assets/
│   ├── config/
│   │   ├── config.json          # 校历、星湖/大旺双校区作息与内置兜底配置
│   │   └── parser.js            # 教务课表 DOM 解析脚本（支持规则热更新）
│   └── icon/                    # 应用图标资源
├── docs/                        # 版本迭代计划与发布记录（v1.0.3 / v1.0.4 / v1.1.0）
├── lib/
│   ├── app.dart                 # 全局状态管理与路由入口
│   ├── models/                  # 课程、考试、课表状态、校区/作息与配置模型
│   ├── services/                # 本地存储、Keystore 加密存密、配置/更新、合并、小组件、提醒与反馈服务
│   └── ui/
│       ├── screens/             # 欢迎引导、今日、整周、教务同步、设置与作者页
│       ├── theme/               # 视觉主题与动效规范
│       └── widgets/             # 作息编辑器、课程弹窗、考试日程、公告横幅、反馈与更新弹窗
├── native/
│   ├── android/                 # Android 原生 Kotlin 桥接、小组件、闹钟与日历同步
│   └── ios/                     # iOS WidgetKit 小组件模板与图标资源
├── scripts/
│   └── prepare_native.mjs       # 生成平台壳工程后注入原生代码与资源配置
├── test/
│   ├── parser_test.mjs          # Node.js 课表与考试解析器单元测试
│   ├── security_validation_test.dart # 域名白名单与更新哈希校验测试
│   └── timetable_logic_test.dart # Dart 课表/考试/校区/作息逻辑单元测试
└── .github/workflows/build.yml  # GitHub Actions 自动化测试与构建流水线
```

## 本地开发与构建

### 环境要求
- Flutter SDK `>= 3.24`（Dart `>= 3.5.0 < 4.0.0`）
- Node.js `>= 18`
- Android SDK / JDK 17（构建 Android APK 时需要）

### 快速构建步骤

```bash
# 1. 克隆仓库
git clone https://github.com/ArousX/gdbtu-kebiao.git
cd gdbtu-kebiao

# 2. 生成平台工程并注入原生小组件与桥接代码
flutter create --org fun.arousx --project-name gdbtu_kebiao --platforms android,ios .
node scripts/prepare_native.mjs

# 3. 安装依赖并运行测试
flutter pub get
node test/parser_test.mjs
flutter analyze
flutter test

# 4. 构建 Android Release APK
flutter build apk --release
```

> 仓库已忽略 `.signing/`、`*.jks`、`key.properties` 等发布签名私钥；本地自编译默认使用调试签名，正式版请使用你自己的 keystore。

## 贡献与二开适配

- 欢迎提交 **Issue** 反馈 Bug 或提出新功能建议，也欢迎直接提 **Pull Request**。
- 如果你想将本应用适配到**其他高校的教务系统**，通常只需修改 `assets/config/config.json`（校历与作息时间）和 `assets/config/parser.js`（教务网页解析逻辑），并通过 `node test/parser_test.mjs` 验证即可。

## 开源协议

本项目基于 **[GNU General Public License v3.0 (GPL-3.0)](LICENSE)** 开源。

简明要点：
- **允许**：自由阅读、学习、修改、二次开发和分发本软件源码。
- **要求**：若你修改本项目并对外分发（包括重新打包 APK 或移植到其他学校），**必须保留原作者版权声明，并同样以 GPL-3.0 协议公开你的完整修改源码**，禁止闭源套壳或去除开源声明后分发。

## 免责声明

- 本项目为学生个人业余独立开发的开源工具，**与广东工商职业技术大学官方及教务处无任何隶属或合作关系**。
- 课表数据来源于学校教务系统页面实时解析，若遇教务系统临时调课、停课或改版，请以学校官方教务系统与任课教师通知为准。
- 本软件按「现状（AS IS）」提供，详见 [LICENSE](LICENSE) 中的免责条款。
