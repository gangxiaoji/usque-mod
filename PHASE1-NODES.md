# Usque 第一期：订阅/节点 + sing-box 接口

## 已完成（代码层）
- `apps/usque_gui/lib/nodes/node_model.dart` 节点/订阅模型（自动更新字段）
- `lib/nodes/subscription_parser.dart` v2rayNG(base64/明文链接 vless/vmess/trojan/ss/hy2/tuic/anytls/shadowtls/naive/socks/http/wireguard/ssh)、sing-box JSON(outbounds/endpoints)、Clash YAML(proxies)
- `lib/nodes/singbox_config.dart` 节点→sing-box outbound/endpoint + 完整配置(tun inbound/dns/route)，覆盖 vless(reality)/vmess/trojan/ss/ss2022/hy2/tuic/anytls/shadowtls/naive/wireguard/socks/http/ssh
- `lib/nodes/node_store.dart` SharedPreferences 持久化、http/https 拉取、到期自动刷新、剪贴板/文件导入
- `lib/nodes/singbox_channel.dart` + 安卓 `SingBoxBridge.kt` MethodChannel（反射 libbox，缺失返回 CORE_MISSING）
- `lib/screens/nodes_screen.dart` 节点页：添加订阅/手动添加/剪贴板/文件导入/节点列表/连接按钮；已接入底部导航（AppSection.nodes）
- `android/app/build.gradle.kts` libbox.aar 存在时自动引入
- 测试 `test/nodes/parser_test_main.dart`（独立 dart）+ `parser_test.dart`（flutter test 包装）

## 未接通（卡点）
1. libbox.aar：官方 sing-box 不在 release 发 AAR，需 Go + SagerNet gomobile + Android NDK r28 + JDK17 自编（`make lib_install && make lib_android`），产物放 `android/app/libs/libbox.aar`。本机无 Go/NDK/Android SDK，未编。
2. PlatformInterface/TUN 接线：SingBoxBridge.start 在 AAR 存在时仍返回 CORE_NOT_WIRED，需按锁定版本 libbox API 实现 openTun（复用 UsqueVpnService.Builder）、protect、接口监听，并在服务进程跑 BoxService。
3. 二维码扫码导入未做（需相机插件），剪贴板/文件/链接已做。
4. XHTTP 传输 sing-box 不支持（配置生成器会标注），二期 Xray 内核解决。

## 验证状态
- sing-box 1.12.12 官方二进制 `check` 通过配置生成器等价 JSON（reality/vision/tun/dns）。
- Dart/Flutter 工具链在本 VM 无法运行（Dart VM kernel-service Bus error，`dart --version` 可、`dart format/run` 崩），且无 Flutter/Android SDK，**未构建 APK、未跑通单测**，需在正常开发机执行：
  `flutter test test/nodes/parser_test.dart && flutter build apk --debug`

## 自定义节点作辅助/链式出口（2026-12-29 补充）
- 节点用途标记 NodeRole{direct,helper,chain}；选择持久化在 NodeStore（helperIdentity/chainIdentity）。
- 入口：出口页 WARP 标签辅助来源组「自定义节点」；链式代理页「自定义节点」；共用 node_role_picker.dart。
- 桥接：buildNodeBridgeConfigJson() 生成无 TUN 的 sing-box 配置（mixed 127.0.0.1:2080 → 节点出站），引擎用原生 SOCKS5 辅助/链式来源指向该端口。未接通部分：桥接前台服务（非 TUN）、SOCKS5 chain profile 的创建与写入、启停顺序，见 BUILD-LOG 2026-12-29 23:51 条目。

## 自动选最快 + 延迟测试 + 分组（2026-12-30 补充，ZedSecure 式）
- 分组：节点页顶部标签「全部节点 / 手动节点 / 各订阅」，带节点数；选中订阅时显示分组卡（节点数、更新时间、链接、刷新按钮）。
- 自动项：每个分组列表第一项「自动·分组名」，副标题显示当前最快节点与延迟；连接走 sing-box `urltest` 出站组（buildAutoSingBoxConfig：全部节点出站 tag 唯一化、上限 300 个已知最快优先、每 3 分钟探 https://www.gstatic.com/generate_204、tolerance 50ms），失效由内核自动转移到下一个最快节点。选择持久化 NodeStore.autoGroup（'all'/'manual'/订阅 id），单节点连接会清掉自动选择。
- 延迟测试：「延迟测试」按钮对当前分组并发测速（latency.dart，32 并发 TCP 连接计时 3s 超时，UDP 协议同端口 TCP 探测近似），进度显示 done/total；结果持久化 NodeStore.latencyMs，列表右侧显示 ms（<200 绿、<600 橙、超时/更高红）；「按延迟排序」开关持久化，超时沉底。
- 验证：flutter analyze 仅 info；test/nodes 全过（新增 auto_test：urltest 配置结构/唯一 tag、fastestNode、本地 Socket 实测延迟与超时）。urltest 配置未用 sing-box 二进制 check（本机无现成二进制），结构按 1.12 文档字段，真机连接时验证。

## 文件夹/删除/换地址/双延迟/批量菜单（2026-12-30 实测反馈补充）
- 文件夹：NodeFolder 模型 + 订阅 folderId；默认文件夹常驻不可删，旧数据（无文件夹）自动归入默认文件夹；新建/重命名/删除整个文件夹（连带订阅+节点，确认弹窗）/上移下移排序持久化。添加订阅可选文件夹，订阅可移动到别的文件夹；多选移动节点用节点 folderId 覆盖。
- 删除：订阅行菜单删除订阅（连带节点）、手动节点菜单删除、删除重复项（按 identity 去重）、删除无效项（TCP 超时或真实延迟失败，未测的不删）、删除所有节点（保留订阅/文件夹）；均有确认弹窗（去重除外）。右上角 ⋮ 菜单：全部更新/多选/删除重复项/删除无效项/删除所有节点。
- 多选：菜单进多选模式，勾选节点后底部栏批量删除/移动到文件夹。
- 换地址：订阅菜单「编辑/换地址」改名/改 URL/改文件夹，URL 变了保存后自动重新拉取。
- 双延迟：TCP 延迟=Socket 连接计时（并发）；真实延迟=经节点真发 HTTP 请求计时——socks/http 节点 Dart 直连代理请求 cp.cloudflare.com/generate_204，其余协议临时起 sing-box 桥接配置（mixed 127.0.0.1:2080 无 TUN）经本地代理请求后停掉，逐个串行测；连接中测真实延迟会提示先断开；无内核时只测 socks/http、其余跳过不记失败。UI 有 TCP/真实切换，节点行双值显示，排序与自动最快优先真实延迟。文件夹/订阅/单节点均可单独测（菜单或节点行菜单）。
- 每文件夹/订阅「自动·当前最快」只在该组节点内 urltest，与全局自动互不干扰（group 键 folder:<id>/订阅 id）。
- AmneziaWG：awg://、amneziawg:// 链接可导入显示，jc/jmin/jmax/s1/s2/h1-h4/i1-i5 存 extra；连接走 sing-box wireguard endpoint（原版 sing-box 无 AWG 混淆，服务器强制混淆时可能握手失败）。
- 修 SingBoxVpnService.kt readWIFIState 改 WIFIState("", "")。
- 顺带修订阅/文件夹 id 毫秒撞号（改微秒+随机）。
- 验证：flutter test test/nodes/ 24/24 全过（新增 folder/real_latency/batch_awg 测试）；flutter analyze 相关文件 0 error/warning（仅 info）。

## 小诸葛 9.9.9（2026-12-30）
- 应用名「小诸葛」，版本 9.9.9+999，包名不变可覆盖安装；图标/启动图/封面为八卦阵图。

## FlClash 风格 UI（2026-12-30）
默认蓝 seed #0A84FF、浅灰底白卡 28dp、仪表盘首页（状态/电源/速度双格/出站模式/配置卡）、服务器页卡片化+搜索、悬浮胶囊底部导航、设置页主题模式/纯黑/主题色彩点（持久化）。出站模式为 UI 持久化状态，未接引擎路由。

## 订阅自动更新间隔（2026-12-30）
- 入口：添加订阅弹窗、编辑订阅弹窗的「自动更新」下拉（关闭/每小时/每6小时/每12小时/每天/每周）；设置页应用分组「订阅自动更新」设新订阅默认间隔。
- 订阅行显示间隔与下次更新时间；到期在打开节点页时刷新，页面打开期间每 15 分钟复查。

## 全局自动选最快（2026-12-30 补充）
- 入口：节点页顶部「全部节点」标签，列表第一项「自动·全部节点」，对所有订阅节点（跨全部文件夹/订阅，含手动节点）起作用；文件夹/订阅内部的「自动·组名」只管组内，两者并存互不干扰。
- 默认行为：首次打开/从未选过默认选中全局自动；手动选了单节点或组内自动后按选择持久化；删除所选文件夹/订阅后自动回退全局自动。

- 不预置任何订阅，首次打开节点页为空，用户自行添加。

## 包名（2026-12-30）
- 包名 `io.github.zhuge555.xiaozhuge`，与原版 Usque 共存；与此前同名版本不能覆盖安装、数据不互通，节点/订阅需重新添加。

## 毛玻璃主题与统一视觉（2026-12-30）
- 入口：设置页应用分组「主题风格」标准/毛玻璃，持久化；与主题模式（自动/浅/深）、纯黑、主题色彩组合生效，渐变背景跟随主题色。
- 毛玻璃：半透明卡片+高光边框，大卡片与悬浮导航高斯模糊，列表行只半透明；全 App 颜色走 colorScheme/tokens，图标统一 Lucide 圆角一套+统一尺寸规范。

## 添加服务器 / WARP 导入 / 编辑配置（2026-12-30）
- 入口：服务器页右上角 + → 添加服务器底部弹窗（导入组+隧道组，免费/即将支持徽标；二维码/图片扫码/Psiphon/Tor 未接标即将支持，.ovpn 提示引擎即将支持）。
- WARP 导入：.conf（wgcf/AWG/[Device]）与 JSON（扁平/interface+peer/sing-box endpoint）从文件/剪贴板/自定义 JSON/.zip 导入；可改服务协议（WireGuard；MASQUE 引擎未支持禁用）、名称、地址、端口；安装时选保持原样/混淆，混淆自动生成保存 AWG 参数（Jc/Jmin/Jmax/S1/S2/H1-H4，字段集对齐 ZedSecure 的 S1-S4/I1-I5 解析），服务器端须同步相同参数、官方 WARP 不支持混淆。连接走 sing-box wireguard endpoint，混淆参数待引擎支持。
- 编辑配置：节点行菜单「编辑配置」改全部字段并校验必填/端口；订阅节点保存为手动副本不被刷新覆盖，原节点不变。

## WARP 本机已注册账号节点（2026-12-30）
- 入口：添加服务器 → 隧道组「Cloudflare WARP（使用本机已注册账号）」；原文件导入保留为「Cloudflare WARP 配置文件」。
- 本机账号是 MASQUE 身份（P-256/P-384），凭据只在引擎保险库中，节点不保存任何密钥，只引用 profile 并记录 license 状态/账号类型/组织/分配地址/endpoint。连接走原 Usque 引擎（同首页电源按钮），不走 sing-box；不进自动组，真实延迟不测（TCP 延迟可测 endpoint）。
- 协议选择：MASQUE 可用（走引擎）；WireGuard 禁用并注明——本机账号无 WG 密钥、引擎无 WG 注册，要用 WG 请导入配置文件。
- 可改名称/地址/端口（地址/端口为节点记录，实际连接走首页当前配置 endpoint）；同样弹保持原样/混淆安装，混淆自动生成保存 AWG 参数并注明官方服务器不支持、无法生效，协议保持 MASQUE。
- 未注册时弹窗提示先在首页注册/连接一次。

## 文件夹/单节点定时测延迟（2026-12-30）
- 入口：文件夹卡菜单「定时测延迟」、节点行菜单「定时测延迟」；间隔跟随全局（节点为跟随文件夹）/关闭/每15分钟/每30分钟/每小时/每6小时/每天，类型跟随/TCP/真实/两者。设置页「文件夹定时测延迟」「定时测延迟类型」设全局默认（默认关闭/TCP）。
- 优先级：单节点单独设置 > 文件夹设置 > 全局默认；单节点设置按 identity 持久化，订阅刷新后保留。文件夹卡显示下次测延迟时间。
- 执行：打开服务器页时检查、页面打开期间每分钟复查，到期自动跑并更新延迟显示与自动最快选择；仅 App 打开期间跑，后台不跑（系统限制）。
