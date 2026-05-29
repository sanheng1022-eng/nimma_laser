# Nimma 激光器 MATLAB 上位机 + 模拟激光器 — 实施计划

**TL;DR** — 构建 MATLAB R2025a 代码式 GUI 上位机控制 Nimma Nd:YAG 激光器，同时构建一个高保真的进程内模拟激光器用于无硬件环境下的开发与验证。采用分层架构（协议层→状态机→通信接口→GUI），模拟器与真机共用同一协议与状态机代码，最小化 debug 迭代。

---

## 一、架构总览

```
┌─────────────────────────────────────────────┐
│                  GUI Layer                   │
│  CommunicationPanel / ParameterPanel        │
│  OperationPanel / StatusPanel / LogPanel    │
└──────────────────┬──────────────────────────┘
                   │ 调用
┌──────────────────▼──────────────────────────┐
│           Business Logic Layer              │
│  LaserStateMachine / CommandQueue           │
└──────────────────┬──────────────────────────┘
                   │ 调用
┌──────────────────▼──────────────────────────┐
│          Communication Interface            │
│  SerialLaserInterface (真机)                │
│  SimulatedLaserInterface (模拟,进程内直调)   │
└──────────────────┬──────────────────────────┘
                   │ 使用
┌──────────────────▼──────────────────────────┐
│             Protocol Layer                  │
│  LaserProtocol (编解码/帧校验)              │
└──────────────────┬──────────────────────────┘
                   │ 共享
┌──────────────────▼──────────────────────────┐
│            Simulated Laser                  │
│  复用 LaserProtocol + LaserStateMachine     │
│  支持命令行故障注入                          │
└─────────────────────────────────────────────┘
```

**核心设计决策**：
- 模拟器与 GUI **进程内直接调用**，无需虚拟串口驱动，开发效率最高
- 真机时仅需将 `SimulatedLaserInterface` 替换为 `SerialLaserInterface`，其余代码零改动
- 协议编解码与状态机代码完全共享，消除真机/模拟器的行为偏差
- 使用 MATLAB `classdef` + `uifigure` 现代组件体系

---

## 二、文件结构

```
d:\python code\Nimma_laser\
├── main.m                          % 启动入口: 选择模拟/真机模式, 启动 GUI
├── LaserProtocol.m                 % 协议编解码 (静态方法类)
├── LaserStateMachine.m             % 状态机 (枚举 + 转移逻辑)
├── CommandQueue.m                  % 优先级命令队列
├── LaserInterface.m                % 通信接口抽象类
├── SerialLaserInterface.m          % RS232 串口实现
├── SimulatedLaserInterface.m       % 进程内模拟实现 (包装 SimulatedLaser)
├── SimulatedLaser.m                % 模拟激光器核心
├── LaserControlGUI.m               % 主 GUI (uifigure, 组装各面板)
├── CommunicationPanel.m            % 通信控制区面板
├── ParameterPanel.m                % 参数设置区面板
├── OperationPanel.m                % 操作控制区面板
├── StatusPanel.m                   % 状态显示区面板
├── LogPanel.m                      % 日志区面板
├── test_protocol.m                 % 协议编解码测试
├── test_state_machine.m            % 状态机测试
├── test_simulator.m                % 模拟器测试
└── test_integration.m              % GUI-模拟器集成测试
```

---

## 三、实现步骤（分 5 个阶段）

### 阶段 A：协议层 + 状态机（基础，无外部依赖）

**Step A1 — `LaserProtocol.m`** — 协议编解码静态类
- 定义所有命令码常量 (CMD_CONNECT=0x11, CMD_VOLTAGE=0x22, …)
- 静态方法 `encode(cmdCode, dataBytes)` → `uint8(1,10)` 完整帧
  - 自动拼接帧头 `0x01` + 命令码 + 4字节数据区(不足补0) + 帧尾 `[0xCC,0x33,0xC3,0x3C]`
- 静态方法 `decode(rawBytes)` → struct(`cmd`, `data1..4`, `raw`)
  - 校验帧头、帧尾、长度=10，不合法返回 `NaN` 或抛自定义异常
- 静态方法 `voltageToBytes(ratio)` / `bytesToVoltage(VIH,VIL)` — 电压比 ↔ 双字节转换
- 静态方法 `isValidFrame(bytes)` → logical
- 静态方法 `commandName(cmdCode)` → 人类可读名称（用于日志）
- 静态方法 `parseResponse(bytes)` → struct(`type`, `params`)  — 将 38 种响应归类

> **关键细节**: 命令码 `0xbb` (调Q) 在 MATLAB 中写作 `hex2dec('bb')` 即 187。所有常量用 `uint8()` 包装避免类型混淆。

**Step A2 — `LaserStateMachine.m`** — 状态机
- 枚举状态: `DISCONNECTED`, `CONNECTED`, `PREIGNITION`, `WORKING`, `LASING`, `FAULT`
- 属性: `State`, `VoltageRatio`(1–1000), `LampFreq`, `QDivider`, `TriggerMode`(enum), `SingleShotEnabled`, `FaultType`
- 方法 `canTransition(newState)` → logical — 校验合法转移:
  - DISCONNECTED → CONNECTED (联机成功)
  - CONNECTED → PREIGNITION (开预燃)
  - PREIGNITION → WORKING (开工作)
  - WORKING → LASING (开调Q)
  - 反向: LASING→WORKING→PREIGNITION→CONNECTED (逐步关闭)
  - DISCONNECTED → DISCONNECTED (断开确认)
  - ANY(非DISCONNECTED) → FAULT (故障)
  - FAULT → CONNECTED (故障清除)
- 方法 `transition(newState)` — 执行转移，不合法则抛异常
- 方法 `canSetParameter(param, newValue)` → logical:
  - 电压比和灯频率：仅在 CONNECTED 或 PREIGNITION 状态下可修改（WORKING/LASING 下禁止）
  - 分频系数：仅在 CONNECTED 或 PREIGNITION 状态下可修改
  - 触发模式：在 CONNECTED 或 PREIGNITION 状态下均可修改（WORKING/LASING 下禁止）
    > ⚠️ 原需求文档说"选择触发模式应在开预燃之前"，但实际设备操作示例显示可在预燃后、工作前设置。模拟器以实际设备行为为准。
- 互锁规则内嵌为断言

**Step A3 — `CommandQueue.m`** — 优先级命令队列
- 属性: `normalQueue` (FIFO cell array), `emergencyQueue` (LIFO)
- 方法 `enqueue(cmdBytes, priority)` — priority='normal'|'emergency'
- 方法 `dequeue()` → 优先取 emergencyQueue，为空则取 normalQueue
- 方法 `flushNormal()` — 清空普通队列（急停时调用）
- 方法 `emergencyStopSequence()` — 生成关调Q→停工作→关预燃三个命令并入队

### 阶段 B：模拟激光器（依赖阶段 A）

**Step B1 — `SimulatedLaser.m`** — 核心模拟器 *(依赖 A1, A2)*
- 内部持有 `LaserStateMachine` 实例
- 属性: `ResponseDelay`(默认0.05s), `PreignitionDelay`(默认0.3s), `WorkDelay`(默认0.2s)
- 方法 `processCommand(cmdBytes)` → `responseBytes`:
  1. 用 `LaserProtocol.decode()` 解析命令
  2. 校验状态转移合法性（调用 stateMachine）
  3. 校验参数合法性
  4. 模拟处理延迟 (`pause(ResponseDelay)`)
  5. 执行状态转移/参数更新
  6. 构造并返回响应帧
- 命令处理逻辑逐条实现 18 种下传命令:
  - 联机 `0x11`: 若 `data1==0 && data2==0` → 连接，返回当前电压比+频率
  - 断开 `0x11,0x00,0x11`: → 断开，状态归 DISCONNECTED
  - 电压设置 `0x22`: 若非 WORKING/LASING → 更新电压比，返回确认
  - 频率设置 `0x44`: 更新灯频率
  - 分频系数 `0x33`: 更新分频系数，注意0=单次触发模式
  - 预燃 `0x55`: data2==0x55→开, data2==0x00→关, 检查前置条件
  - 工作 `0x66`: data2==0x66→开, 0x00→停, 0x11→单次触发执行
  - 调Q `0xbb`: data2==0xbb→开, 0x00→关
  - 时统 `0x77`: data2==0x77→外时统, 0x00→内时统, 0x01→外有Q, 0x02→外无Q
    > ⚠️ 外时统切换需两步：先发 `01 77 00 77`（外时统开），再发 `01 77 00 01/02`（有Q/无Q）
  - 单次触发 `0xaa`: data2==0xaa→开, 0x00→关
- 方法 `injectFault(faultType)` — 'water'|'door', 发送故障帧给监听者
- 方法 `clearFault()` — 清除故障状态
- 方法 `getStatusSummary()` → struct — 返回完整状态快照

> **关键行为细节**:
> - 工作状态下收到电压设置命令 → 返回错误（回复原电压值或特定错误帧）
> - 预燃未开时收到工作命令 → 忽略/返回错误
> - 单次触发执行命令仅在 SingleShotEnabled && State==WORKING 时有效
> - 外时统模式切换在 CONNECTED 或 PREIGNITION 状态有效（即工作开启前均可设置）

**Step B2 — `SimulatedLaserInterface.m`** — 通信接口适配器 *(依赖 B1)*
- 继承 `LaserInterface` 抽象类
- 内部持有 `SimulatedLaser` 实例
- 实现 `connect()`, `disconnect()`, `sendCommand(bytes)`, `readResponse()`, `getStatus()`
- `connect()` → 调用 `sim.processCommand(联机命令)`, 返回连接状态
- `sendCommand()` → 直接调用 `sim.processCommand()`, 无序列化开销
- 模拟串口的行为：`readResponse()` 返回最近一次的响应
- 支持 `setCallback(@onDataReceived)` — 模拟故障主动上传

### 阶段 C：GUI 面板（各面板独立开发，最后组装）

**Step C1 — `LogPanel.m`** — 日志区 *(无依赖)*
- `uigridlayout` 内嵌 `uitextarea`（只读，等宽字体）
- 方法 `log(message, type)` — type='info'|'warning'|'error'|'hex'
- HEX 数据以 `[TX] AA BB CC ...` / `[RX] AA BB CC ...` 格式显示
- 自动添加时间戳
- 支持日志导出为 `.txt`

**Step C2 — `StatusPanel.m`** — 状态显示区 *(无依赖)*
- 使用 `uilamp` 组件显示 6 种设备状态（灰色/黄色/橙色/绿色/红色闪烁/红色常亮）
- 显示当前参数值：电压比、灯频率、分频系数、实际出光频率(=灯频率/分频系数)、触发模式
- 显示不可用标注：冷却水温（灰色文字 + "不可用" 标记）
- 方法 `updateStatus(stateInfo)` — stateInfo 为 struct，来自状态机快照

**Step C3 — `ParameterPanel.m`** — 参数设置区 *(无依赖)*
- 电压比: `uispinner` (范围1-1000, 步长1, 初始850)
- 灯频率: `uispinner` + 警告标签 "⚠ 修改灯频率影响热平衡"
- 分频系数: `uispinner` + 实际出光频率实时计算显示
- 触发模式: `uidropdown` (内时统/外时统有Q/外时统无Q)
  - 选择外时统时显示 BNC 信号要求提示
  - **选择外时统模式时需发送两条命令**：先 `01 77 00 77`（外时统开），再 `01 77 00 01/02`（有Q/无Q）；切回内时统仅需 `01 77 00 00`
- 方法 `setEnabled(logical)` — 工作状态下整体禁用
- 方法 `getValues()` → struct
- 方法 `setValues(struct)` — 用于从设备同步参数
- 回调事件: `ValueChanged` 事件，GUI 主控制器监听

**Step C4 — `OperationPanel.m`** — 操作控制区 *(无依赖)*
- 按钮排列（自上而下，反映操作顺序）:
  - 开预燃 / 关预燃（两个按钮）
  - 开工作 / 停工作（两个按钮）
  - 开调Q / 关调Q（两个按钮）
  - 单次触发 开/关 + 执行按钮
  - 🚨 **紧急停止**（大红按钮，始终可用）
- 每个按钮根据当前状态决定 enabled/disabled
- 方法 `updateButtonStates(state)` — 根据状态机状态启用/禁用按钮
- 回调事件: `PreignitionOn`, `PreignitionOff`, `WorkOn`, `WorkOff`, `QSwitchOn`, `QSwitchOff`, `EmergencyStop`, `SingleShotExec`
- 关键操作（开预燃/工作/调Q）点击后弹出 `uiconfirm` 确认对话框

**Step C5 — `CommunicationPanel.m`** — 通信控制区 *(无依赖)*
- 串口选择: `uidropdown` (自动枚举可用串口) + 刷新按钮
- 模式选择: `uidropdown` (模拟器/串口)
- 连接/断开按钮
- 状态指示灯: `uilamp`
- 连接前提示: "请确认手控盒已按PC键" 对话框
- 方法 `setAvailablePorts(ports)` / `refreshPorts()`
- 回调事件: `Connect`, `Disconnect`

### 阶段 D：主 GUI 组装与集成（依赖 C1-C5, B2）

**Step D1 — `LaserInterface.m`** — 抽象接口 *(依赖 A1)*
- 抽象方法: `connect()`, `disconnect()`, `sendCommand(bytes)`, `isConnected()`
- 抽象方法: `setDataCallback(@callback)` — 接收上行数据的回调
- 工厂方法: `createInterface(mode)` — 'serial'→SerialLaserInterface, 'simulator'→SimulatedLaserInterface

**Step D2 — `SerialLaserInterface.m`** — 真机串口实现 *(依赖 D1)*
- 使用 MATLAB R2025a `serialport()` 对象
- 配置: 波特率19200, 8数据位, 1停止位, 无校验
- `configureCallback(port, "byte", 10, @onBytesReceived)` — 每收到10字节触发
- 实现超时机制: `read()` 带 timeout，超时后报告通信异常
- 断线检测：连续 N 次无响应 → 通知上层

**Step D3 — `LaserControlGUI.m`** — 主 GUI *(依赖 D1, C1-C5, A2, A3)*
- 使用 `uifigure` 创建主窗口（尺寸约 900×700）
- 使用 `uigridlayout` 组织五大区域（顶部通信区、左侧参数区、中央操作区、右侧状态区、底部日志区）
- 持有: LaserInterface, LaserStateMachine, CommandQueue, 各 Panel 对象
- 核心方法:
  - `onConnect(mode, port)` — 创建接口、连接、初始化心跳定时器
  - `onDisconnect()` — 安全关闭流程（关调Q→停工作→关预燃→断开）
  - `onParameterChanged(values)` — 校验→编码→入队→发送（触发模式切换需发2条命令序列）
  - `onOperationCommand(cmd)` — 互锁检查→确认对话框→编码→入队→发送
  - `onEmergencyStop()` — 清空队列→插入急停序列→发送
  - `onDataReceived(bytes)` — 解码→更新状态机→更新GUI→记录日志
  - `onHeartbeat()` — 定时器回调，发送状态查询，检测超时
- 心跳定时器: `timer` 对象，Period=2s，查询关键状态
- 状态同步: 每次收到响应后更新 `LaserStateMachine` → 推送到各 Panel

### 阶段 E：测试与验证（可与阶段 D 并行）

**Step E1 — `test_protocol.m`** — 协议测试 *(依赖 A1)*
- 测试所有 18 条下传命令的编码正确性（比对文档中给的字节序列）
- 测试所有 20 条上传响应的解码正确性（含联机响应的电压/频率解析）
- 测试 2 条故障帧的解码
- 测试帧校验：非法帧头、非法帧尾、长度不对、数据越界
- 测试电压比编码往返: `bytesToVoltage(voltageToBytes(x)) == x` for x=1,500,850,1000
- **使用示例文档的真实数据验证**：680V→`02 A8`、10Hz→`0A`、分频5→`05`、单次触发执行→`01 66 00 11`

**Step E2 — `test_state_machine.m`** — 状态机测试 *(依赖 A2)*
- 测试所有合法状态转移
- 测试所有非法转移被拒绝（如从 CONNECTED 直接跳到 WORKING）
- 测试参数修改约束（WORKING 状态下改电压被拒）
- 测试故障注入与恢复
- 测试紧急停止序列的状态变化

**Step E3 — `test_simulator.m`** — 模拟器测试 *(依赖 B1)*
- 模拟完整操作流程: 联机→设参数→开预燃→开工作→开调Q→关调Q→停工作→关预燃→断开
- 测试非法操作被拒绝（未开预燃直接开工作）
- 测试故障注入后的行为
- 测试参数边界值 (电压比1, 1000)
- 测试所有 4 种触发模式切换（含两步命令序列）
- **参照示例文档验证 5 种标准操作场景**:
  1. 正常出光流程（联机→预燃→工作→调Q→逆序关闭）
  2. 改参数出光（设680V/10Hz/分频5→完整出光）
  3. 单次触发（灯频1Hz+分频0→单次触发执行）
  4. 外时统有Q（预燃后→外时统开→外有Q→工作）
  5. 外时统无Q（预燃后→外时统开→外无Q→工作→调Q）

**Step E4 — `test_integration.m`** — 集成测试 *(依赖 D3, B1)*
- 自动启动 GUI + 模拟器
- 脚本化执行完整操作序列
- 验证 GUI 状态显示与模拟器状态一致
- 验证日志输出完整
- 验证紧急停止功能
- 测试心跳检测与断线重连

---

## 四、关键文件与参考

| 文件 | 路径 | 用途 |
|------|------|------|
| 需求文档 | `Nimma激光器上位机功能需求分析.md` | 完整功能规格、38条协议帧汇总、UI布局、安全互锁规则 |
| 协议文档 | `电源串口通讯协议.md` | 命令/响应字节序列（与需求文档一致） |
| 示例操作 | `串口协议逻辑控制图 及示例操作.docx` | **真实操作流程参考**，含正确操作顺序和16进制字节范例 |

**协议实现参考** — 关键编码规则:
- 帧固定10字节: `[01, CMD, D1, D2, D3, D4, CC, 33, C3, 3C]`
- 电压比编码: `value` → `VIH=bitshift(value,-8)`, `VIL=bitand(value,0xFF)`
- 分频系数0 = 单次触发模式
- 特殊命令码: `0xbb`(调Q), `0xaa`(单次触发), `0x88`(故障)

**来自示例文档的测试数据（直接写入 test_protocol.m 作为断言）**:

| 操作 | 十进制参数 | 十六进制编码 | 完整帧 |
|------|-----------|-------------|--------|
| 电压比680 | 680 | VIH=02, VIL=A8 | `01 22 02 A8 00 00 CC 33 C3 3C` |
| 灯频率10Hz | 10 | freqQ=0A | `01 44 00 0A 00 00 CC 33 C3 3C` |
| 分频系数5 | 5 | freqQ=05 | `01 33 00 05 00 00 CC 33 C3 3C` |
| 单次触发(灯频1Hz) | 1 | freqQ=01 | `01 44 00 01 00 00 CC 33 C3 3C` |
| 单次触发(分频0) | 0 | freqQ=00 | `01 33 00 00 00 00 CC 33 C3 3C` |
| 单次触发执行 | — | — | `01 66 00 11 00 00 CC 33 C3 3C` |

**来自示例文档的完整操作序列（直接写入 test_simulator.m / test_integration.m）**:

1. **正常出光流程**：联机 → 开预燃 → 开工作(氙灯闪) → 开调Q(出光) → 关调Q → 停工作 → 关预燃 → 断开
2. **改参数出光**：联机 → 设电压680V → 设频率10Hz → 设分频5 → 开预燃 → 开工作 → 开调Q
3. **单次触发**：联机 → 设灯频1Hz → 设分频0 → 开预燃 → 开工作 → 发单次触发执行(每发一次出一个脉冲)
4. **外时统有Q**：联机 → 开预燃 → 外时统开 → 外时统有Q → 开TTL信号 → 开工作 → 出光
5. **外时统无Q**：联机 → 开预燃 → 外时统开 → 外时统无Q → 开TTL信号 → 开工作 → 开调Q → 出光

---

## 五、验证清单

1. **`test_protocol.m` 全部通过** — 38条命令/响应编解码无误
2. **`test_state_machine.m` 全部通过** — 状态转移与互锁逻辑正确
3. **`test_simulator.m` 全部通过** — 模拟器行为与文档一致
4. **`test_integration.m` 全部通过** — GUI与模拟器端到端工作正常
5. **手动验证** — 启动 `main.m`，在模拟器模式下走完完整操作流程，确认:
   - 5个面板布局正确，控件响应正常
   - 按钮使能/禁用符合互锁规则
   - 状态指示灯颜色正确切换
   - 日志区正确记录所有通信数据（HEX格式）
   - 紧急停止按钮在所有状态下均可点击
   - 参数修改在工作状态下被正确禁用
   - 命令行 `sim.injectFault('water')` 触发 GUI 故障报警

---

## 六、决策记录

| 决策 | 选择 | 理由 |
|------|------|------|
| 模拟器通信方式 | 进程内直接调用 | 无需虚拟串口驱动，开发效率最高，切换真机仅换一个实现类 |
| 模拟器控制方式 | 命令行方法调用 | 简洁，无需额外GUI，满足故障注入需求 |
| GUI 技术栈 | `uifigure` + 现代组件 | MATLAB R2025a 完全支持，界面美观，代码简洁 |
| 代码组织 | `classdef` 类文件 | 封装性好，与分层架构匹配，MATLAB OOP 成熟稳定 |
| 测试策略 | 脚本化单元测试 | 可重复运行，覆盖所有命令和状态转移 |

---

## 七、排除范围（明确不做）

- **不实现 App Designer `.mlapp` 文件** — 使用纯代码 `uifigure` 方案
- **不实现数据趋势图/图表功能** — 需求文档未明确要求，可作为后续扩展
- **不实现 MATLAB 之外的部署方式** — 不打包为 standalone exe
- **不实现虚拟 COM 端口驱动方案** — 选用进程内模拟替代
- **不实现多语言/国际化** — 界面使用中文，与需求文档一致
- **冷却水温监控** — 标注不可用（串口无法获取），不加模拟值
