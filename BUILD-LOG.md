# BUILD LOG
2026-12-29 13:08:51 go1.24.5 extracted
2026-12-29 13:24:11 sdk platform/build-tools/platform-tools extracted; sdkmanager failed via proxy, direct zips used
2026-12-29 13:48:08 flutter/ndk first chunked downloads corrupted by range-resume; redoing fresh small chunks
2026-12-29 13:52:29 NDK 29.0.14206865 extracted+verified
2026-12-29 14:08:48 libbox.aar built (arm64, sing-box v1.12.12) 15M, copied to app/libs
2026-12-29 14:24:17 flutter cloned stable; first run pending user confirmation
2026-12-29 14:36:10 flutter 3.50.4/Dart 3.14.4 works
2026-12-29 14:37:56 parser tests 26/26 pass (fixed clash ws-opts headers nesting)
2026-12-29 14:43:39 gradle daemon fixed with preferIPv4Stack
2026-12-29 15:02:09 APK blocked: gradle daemon outbound TCP reset (other_tcp deny); parser tests pass; libbox+TUN done

## 2026-12-29 23:51 CST 自定义节点作辅助/链式出口（用户补充需求）
- 模型：`NodeRole{direct,helper,chain}` 加入 ProxyNode（role 字段，JSON 往返，旧数据默认 direct）。
- 持久化：NodeStore 新增 helperIdentity/chainIdentity（SharedPreferences `nodes.helper.v1`/`nodes.chain.v1`），`selectForRole()` 同步节点 role 标记。
- UI 入口：出口页 WARP 标签辅助节点来源组（Proton/VPN Gate 并列）加「自定义节点」行；链式代理页来源选择器下加「自定义节点」行；共用 `lib/screens/node_role_picker.dart` 从订阅/手动节点里选，可清除选择，空状态提示先去节点页添加。选中节点名回显在入口副标题。
- 连接逻辑（已备好一半）：引擎原生支持 SOCKS5 作辅助来源（`ExitRegionSettings.sources` 含 socks5Proxy）与链式来源。桥接方案：sing-box 以 `buildNodeBridgeConfigJson(node)` 运行（无 TUN，mixed 入站 127.0.0.1:2080，含 UDP ASSOCIATE，出站为所选节点），引擎以 SOCKS5 来源指向 127.0.0.1:2080 借节点拨 MASQUE/作链式出口，无需改 Rust 引擎。
- 引擎接线卡点（未接通，需真机迭代）：① SingBoxVpnService 目前是 TUN 模式，桥接模式需一个不建 TUN 的普通前台服务跑 libbox；② 连接前需经 `app.chainProfile` 建/选一个指向 127.0.0.1:2080 的 SOCKS5 profile 并写入 profile 的 chainExit/exitRegion.custom，断开后停桥接；③ 与 UsqueVpnService 的启动顺序/生命周期协调。UI 与选择持久化已完成，选了节点暂不会自动改变出口，APK 实测时按此接线。
- 验证：`flutter analyze` 相关文件仅 info 级提示；`flutter test test/nodes/` 全过（解析器 26 + 新增 role/桥接配置测试）。
- APK 打包仍卡 other_tcp 权限（见上），未变。

## 2026-12-30 00:03 CST 自动选最快/延迟测试/分组
- 新增 lib/nodes/latency.dart（并发 TCP 测速、fastestNode）；NodeStore 持久化 latencyMs/autoGroup/sortByLatency + nodesInGroup/groupName；singbox_config 新增 buildAutoSingBoxConfig（urltest）；SingBoxChannel.startAuto；节点页分组标签+订阅卡+自动项+测速按钮+延迟显示/排序。
- flutter analyze 仅 info；flutter test test/nodes/ 全过（解析器 26 + role 2 + auto 3）。
- 与辅助/链式自定义节点入口同包；APK 仍卡 other_tcp 权限，未变。

## 2026-12-30 02:01 CST 外部构建反馈（用户转述另一 AI）
- 对方用自写最小构建配置在单独目录编译成功，产物 debug APK 154MB arm64，包名 io.github.georgexie2333.usque 0.4.1(34)，签名不同需先卸载官方版。
- 源码笔误修复：SingBoxVpnService.kt readWIFIState() 与 libbox.aar 接口不一致，需改 WIFIState("", "")（原 WIFIState()/state.ssid/state.bssid 编不过）。
- 包内 android/local.properties 的 flutter.sdk/sdk.dir 为本机路径、android/gradle.properties 带 proxyHost/proxyPort=18082，他机使用需删改。

## 2026-12-30 02:18-02:25 CST 文件夹/删除/双延迟/批量菜单/AWG
- node_model: NodeFolder、订阅 folderId、节点 folderId 覆盖、NodeProtocol.amneziawg。
- node_store: 文件夹 CRUD/排序/整删、删订阅/删节点/批量删/多选移动/去重/删无效/删全部/全部更新、editSubscription 换地址、realLatencyMs 持久化、effectiveLatency 优先真实、id 防撞。
- latency: LatencyKind、socks/http 真实代理请求、串行真实测速、fastestNodePreferReal；singbox_channel.realLatency 桥接配置经 127.0.0.1:2080 真发请求。
- nodes_screen: 文件夹标签+文件夹卡+订阅行菜单（刷新/测速/编辑换地址/移动/删除）、右上角 ⋮ 菜单（全部更新/多选/去重/删无效/删全部）、多选底部栏、TCP/真实切换双值显示、单节点测延迟/删除。
- parser/singbox_config: awg://、amneziawg:// 导入，混淆参数存 extra，连接走 wireguard endpoint（无混淆，注明限制）。
- SingBoxVpnService.kt: WIFIState("", "")。
- 验证: flutter test test/nodes/ 24/24 pass; flutter analyze lib/nodes lib/screens/nodes_screen.dart test/nodes 0 error/warning。未打包 APK。

- 版本 9.9.9+999；应用名「小诸葛」（AndroidManifest label 两处、MaterialApp title、strings 默认值），applicationId 未改可覆盖安装。
- 图标换八卦阵图 bagua-array-clean.png：各密度 ic_launcher/round/foreground/monochrome、launch_image 启动图、tv_banner；launch_background 启用居中启动图。
- flutter test test/nodes/ 25/25 全过（新增 preset_test），analyze 无 error/warning。

## 2026-12-30 FlClash 风格主题/UI（参照 chen08209/FlClash 主题体系，只看样式未抄代码）
- 全局：Material 3，默认 seed 鲜明蓝 #0A84FF（ColorScheme.fromSeed），浅灰背景 #F2F2F7 + 白色大圆角卡片 28dp，按钮/输入框/Chip 胶囊化，导航选中浅蓝胶囊；深色跟随系统（原 ThemePreference 不变）。
- 主题设置：设置页新增纯黑模式（标准/纯黑，深色 surface 纯黑）与主题色彩色点（蓝/青绿/紫/橙/粉/绿切换 seed），均持久化（theme_seed/pure_black），AppController+app.dart 接线。
- 首页（手机）：仪表盘式——状态卡（运行状态点、出口 IP/地区、运行时长、右侧大圆形电源按钮接 connectOrDisconnect）、上传/下载速度双格（snapshot 实时速率）、出站模式卡（规则/全局/直连胶囊，选中蓝底白字，SharedPreferences 持久化；仅 UI 状态，未接引擎路由）、当前配置卡（activeProfile+账号名）；下方保留原流量图与状态卡。桌面首页不变只套主题。
- 服务器页：大标题「服务器」、搜索胶囊（按名称/地址/协议过滤）、分组胶囊标签、文件夹/订阅色块卡、自动项高亮卡、节点行卡片化+延迟彩色粗体。
- 底部导航：悬浮胶囊（四边留白、StadiumBorder、阴影），标签 仪表盘/配置/代理/服务器/工具。
- 验证：flutter analyze 改动文件 0 error/warning（仅 material 弃用 info）；flutter test test/nodes/ 25/25 全过。未打包 APK。

## 2026-12-30 订阅自动更新时间选择
- 间隔选项：关闭/每小时/每6小时/每12小时/每天/每周（NodeSubscription.autoUpdateChoices），添加订阅弹窗与编辑订阅均可选择。
- 订阅行/卡显示「自动更新<间隔> · 下次 MM-DD HH:mm」（关闭显示已关闭，从未更新显示下次打开时更新）。
- 到期逻辑修正：关闭永不到期（此前 0 会被判到期）；从未更新且开启则打开节点页即刷新；节点页打开期间每 15 分钟检查到期并 refreshDue。
- 测试：新增 test/nodes/auto_update_test.dart，flutter test test/nodes/ 29/29 全过；analyze 改动文件仅 info。

## 2026-12-30 全局自动选最快保留（用户补充）
- 节点页「全部节点」视图第一项「自动·全部节点」保留，范围=所有文件夹/所有订阅/手动节点全部节点，与文件夹/订阅内部自动项并存、范围独立。
- 默认选中：首次/从未选过时 autoGroup 默认 'all'；显式选单节点（selectedIdentity 已存）不被覆盖。
- 删除当前选中的文件夹/订阅、删除所有节点后回退全局自动 'all'（旧行为置空）。
- 自动范围不再被搜索框缩小（搜索只过滤列表显示）；全部视图自动项副标题注明对所有订阅节点起作用。
- 新增 test/nodes/global_auto_test.dart（默认全局、单节点不覆盖、全局范围、删组回退）；旧测试 3 处期望同步更新。flutter test test/nodes/ 33/33 全过，analyze 改动文件仅既有 info。

## 2026-12-30 移除预置订阅
- 删除预置订阅常量、首次种订阅逻辑与相关测试；已装设备上已有的订阅不受影响。

## 2026-12-30 包名变更（与原版共存）
- applicationId/namespace 改为 `io.github.zhuge555.xiaozhuge`；Kotlin 主源码 108 文件、测试 81 文件目录迁至 `io/github/zhuge555/xiaozhuge`，package/import、MethodChannel 名、JNI 符号（Rust 侧 `Java_io_github_zhuge555_xiaozhuge_*`）、proguard、桌面（Linux .desktop/.policy 文件名、macOS bundle id、Windows 注册表/偏好目录）同步替换，共 277 文件。
- AndroidManifest 组件为相对名、provider 无 authorities 引用，随 namespace 自动生效。
- 旧包名在代码与配置中零残留；仅上游历史文档 docs/ 与本日志历史条目保留。
- 注意：新包名与此前装的版本不能覆盖安装，数据不互通（订阅/节点需重新添加），可与原版 Usque 同时安装共存。Rust JNI 需随源码重新编译（无预编译 jniLibs 残留问题）。

## 2026-12-30 毛玻璃主题 + 统一色彩/图标
- 主题风格：设置页应用分组新增「主题风格 标准/毛玻璃」（持久化 `theme_style`）。毛玻璃 = seed 色渐变背景+双色光晕（UsqueBackdrop，app.dart builder 注入）、半透明卡片+细高光边框；大卡片（Panel、首页仪表盘卡）与悬浮底部导航走 BackdropFilter 模糊（GlassSurface，sigma 16），列表行/分组容器只半透明不模糊控性能；浅/深/纯黑均适配，纯黑保持黑底微光晕；对话框/菜单/输入框/chip 半透明化；scaffold/appBar 透明露渐变。
- 统一色彩：颜色全走 colorScheme/UsqueTokens；清掉页面写死色（首页状态绿→tokens.success、节点延迟色→success/caution/error、引导页渐变→backdrop/canvas、设置色点勾→UsqueColors.onAccent、导航阴影→scheme.shadow、ZeroTrust 警告白→onAccent、窗口关闭红→UsqueColors.windowClose、ShaderMask 遮罩→onAccent）。lib 内除 usque_theme.dart 外无 Color(0x…)/Colors.white/black 等写死色（transparent 除外）。
- 统一图标：全 App 统一 Lucide 圆角线条一套（原已占绝大多数），清掉混用的 Material Icons.*（节点页/首页/角色选择/设置勾全部换 Lucide 等价图标），lib 内无裸 Icons.* 残留；尺寸规范 UsqueIconSizes（nav 22/list 20/small 18/large 24），全局 iconTheme=list、导航/rail=nav。
- 验证：flutter test test/nodes/ 38/38 全过（新增 glass_theme_test 6 个）；flutter analyze lib 0 error/warning（112 info 为既有 material 弃用提示）。既有失败未动：design_system 2 个（蓝 seed 与上传紫色相距，FlClash 轮引入）、mobile_home 若干（仪表盘 0 B/s，FlClash 轮引入）。未打包 APK。

## 2026-12-30 添加服务器页 + WARP 配置导入 + 单节点编辑配置
- 添加服务器入口：服务器页右上角 + 打开截图式底部弹窗（顶部免费说明横幅；「导入」组：剪贴板/文件(.ovpn/.conf/.json/.zip)/扫描二维码/从图片扫二维码/手动添加/自定义配置 JSON；「隧道」组：Psiphon/Tor/SSH/Cloudflare WARP，免费徽标）。剪贴板/文件/手动/JSON/SSH/WARP 已接现有功能；二维码、图片扫码、Psiphon/Tor 引擎未接，标「即将支持」禁用不做假按钮；.ovpn 导入时明确提示 OpenVPN 引擎即将支持。字段/交互参照 CluvexStudio/ZedSecure（只看功能字段，未抄代码）：AWG 字段集 Jc/Jmin/Jmax/S1-S4/H1-H4/I1-I5、WARP 协议 WireGuard/MASQUE 二分。
- WARP 配置文件导入（lib/nodes/warp_config.dart）：WireGuard .conf（含 wgcf 生成配置、AWG conf、[Device] 段、# Name= 注释命名、IPv6 endpoint）与 JSON（扁平 snake/camel、{interface,peer(s)}、sing-box endpoint 形）解析私钥/公钥/预共享密钥/地址/DNS/MTU/AllowedIPs/Reserved/keepalive；文件/剪贴板/自定义 JSON/.zip（lib/nodes/zip_text.dart 最小解包，stored+deflate）均走同一导入流。导入时可改服务协议（WireGuard 可选；MASQUE 标「引擎未支持」禁用，节点引擎 sing-box 跑不了导入的 MASQUE 配置）、名称、地址、端口。
- 安装方式弹窗：保持原样（原样 WireGuard，剥离混淆参数）/ 混淆安装（自动填写 AmneziaWG 混淆参数 Jc/Jmin/Jmax/S1/S2/H1-H4 合理随机值保存到节点 extra 的 awg_*、协议转 amneziawg，配置文件已有参数保留只补缺失）；弹窗注明服务器端须同步相同混淆参数否则握手失败、官方 WARP 服务器不支持混淆。连接仍走 sing-box wireguard endpoint（原版 sing-box 无 AWG 混淆，参数已保存待引擎支持）。
- 单节点编辑配置（lib/nodes/node_edit.dart）：节点行菜单「编辑配置」，可改名称/协议/地址/端口及协议字段（uuid/密码/用户名/加密方法/flow/SNI/传输/TLS、WG 私钥/公钥/地址/DNS/MTU/AllowedIPs/Reserved、AWG 混淆参数全集）；保存校验必填与端口 1-65535，错误在弹窗内显示不关闭。手动/WARP 节点原地修改；订阅节点保存为手动副本（sourceId 清空、copyId 区分 identity、弹窗与保存提示注明订阅刷新不覆盖副本、原订阅节点不变）。
- 验证：flutter test test/nodes/ 50/50 全过（新增 warp_import_test 8 个：wgcf conf/IPv6+AWG S3S4/JSON 两形/导入编辑/混淆生成与持久化/保持原样剥离/参数范围/zip 解包；node_edit_test 4 个：手动原地改/订阅副本/校验/WARP 字段改）；analyze 改动文件 0 error/warning（仅既有 info）。未打包 APK。

## 2026-12-30 WARP 节点调用本机已注册账号
- 新增 lib/nodes/warp_account.dart：WarpAccountInfo（非敏感账号快照）、warpAccountNode（未注册返回 null）、applyAccountInstallMode（保持原样/混淆，协议保持 MASQUE）。NodeProtocol 新增 masque。
- 事实核查：Usque 注册身份是 MASQUE P-256/P-384，密钥在引擎平台保险库（WarpIdentity），Dart 层只有 ProfileIdentityStatus（license 状态/账号类型/组织/分配 IP/注册 endpoint）；无 WireGuard X25519 密钥，引擎也无 WG 注册接口。故本机账号节点走原引擎 MASQUE（可用），WireGuard 选项禁用注明请导入配置文件；节点不保存任何凭据，只存 profile 引用与非敏感状态。
- UI：添加服务器隧道组拆「Cloudflare WARP（本机账号）」与「Cloudflare WARP 配置文件」；本机账号流程可改名称/地址/端口（记录值，实际连接走首页配置 endpoint）、弹保持原样/混淆（混淆自动填 AWG 参数保存，注明官方不支持无法生效）；未注册弹窗提示先在首页注册/连接一次。节点行副标题标「本机账号」，连接按钮按引擎连接状态显示，点按调用 shell 注入的 connectOrDisconnect。
- 隔离：masque 节点不进 sing-box 自动组（buildAutoSingBoxConfig 过滤、自动组为空时提示）、真实延迟不测（避免测到 direct 占位）、手动添加协议下拉不含 masque、编辑配置保留 masque 选项。
- 接线：shell_screen 给 NodesScreen 注入 warpAccount/onToggleWarpAccount/warpAccountConnected 三个回调（activeProfile+identityStatus 构建快照），NodesScreen 不直接依赖 AppController。
- 验证：flutter test test/nodes/ 55/55 全过（新增 warp_account_test 5 个：凭据转节点无密钥/未注册分支/导入编辑/安装模式/JSON 往返+自动组排除）；analyze 改动文件 0 error/warning（仅既有 info）。未打包 APK。

## 2026-12-30 文件夹/单节点定时测延迟
- 文件夹定时测延迟：每个文件夹可单独设间隔（跟随全局/关闭/每15分钟/每30分钟/每小时/每6小时/每天）与类型（跟随全局/TCP/真实/两者），入口为文件夹卡菜单「定时测延迟」；文件夹卡副标题显示间隔、类型与下次测延迟时间。设置页新增「文件夹定时测延迟」「定时测延迟类型」设全局默认（默认关闭/TCP），未单独设的文件夹跟随全局。
- 单节点定时测延迟：节点行菜单「定时测延迟」单独设间隔/类型，优先级高于文件夹（节点设了按节点，没设跟随文件夹，再跟随全局）；按 node identity 存 NodeStore.nodeLatencySchedules，订阅刷新替换节点对象后仍保留；选跟随文件夹且类型跟随即清除单独设置。
- 执行：服务器页打开时检查一次、之后每分钟检查到期（原 15 分钟订阅检查并入同一 timer）；到期文件夹跑其全部节点、到期单节点单独跑，结果写入延迟表，节点行显示与自动最快选择即时更新。仅 App 打开期间跑，后台不跑（系统限制，弹窗已注明）；真实延迟在连接中仍按原规则提示先断开。
- 验证：flutter test test/nodes/ 60/60 全过（新增 folder_latency_test 5 个：间隔标签/到期判断/全局与文件夹覆盖与持久化/文件夹范围/单节点覆盖优先级与刷新保留）；analyze 改动文件 0 error/warning（仅既有 info）。未打包 APK。
