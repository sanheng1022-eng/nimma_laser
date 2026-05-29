# Nimma 激光器上位机项目

## 项目简介
本项目是一个基于 MATLAB (R2025a) 编写的用于控制 Nimma Nd:YAG 激光器的软件上位机平台。

它提供了一套完整的图形化控制界面 (GUI)，同时实现了一个进程内的“模拟激光器”用于在无硬件连接的情况下进行端到端的开发、验证与调库。

## 文件结构与架构模块

项目总体采用分层架构进行解耦设计：

1. **协议层 (`LaserProtocol.m`)**:
    - 静态类，负责 38 种串口帧命令的编解码和校验。
    - 提供16进制字节与应用层参数（如双字节电压、灯频率等）之间的相互转换。
2. **状态机层 (`LaserStateMachine.m`)**:
    - 作为激光器的“大脑”，维护设备的内部状态枚举（`DISCONNECTED`, `CONNECTED`, `PREIGNITION`, `WORKING`, `LASING`, `FAULT`）。
    - 提供 `canTransition` 和 `canSetParameter` 方法确保所有操作的互锁规则符合使用手册。
3. **驱动与通信层**:
    - `LaserInterface.m`: 抽象接口层
    - `SerialLaserInterface.m`: 真正的串口物理通信类 (19200, 8, 1, 无校验)。
    - `SimulatedLaserInterface.m` / `SimulatedLaser.m`: 高保真进程内模拟器，其复用相同的应用栈。
4. **表示层 (GUI)**:
    - `OperationPanel.m`: 预燃/工作/调Q/单次触发等顺控按键区（已移除独立的"单次开/关"，统一为受分频系数和触发模式条件控制的"单次触发"按钮）
    - `ParameterPanel.m`: 电压比/分频系数/灯频率/触发模式设定区（灯频率与分频系数会根据当前触发模式自动互锁）
    - `StatusPanel.m`: 属性反馈指示灯和只读数据显示面板（不含冷却水温，包含单次触发状态实时映射）
    - `CommunicationPanel.m`: 串口识别与连接区
    - `LogPanel.m`: 命令字节级别的HEX日志反馈
    - `LaserControlGUI.m`: 最顶层的事件编排类，作为各个UI面板的统筹中枢
5. **基础设施（队列）**
    - `CommandQueue.m`: FIFO 的指令缓冲队列，紧急停止序列通过逆序入队（利用 LIFO 反转回正确顺序）保证关闭命令的顺序执行。

## 互锁与状态依赖约定

根据 `Nimma上位机功能需求分析.md` 的设定，所有行为在 `LaserStateMachine.m` 或 `SimulatedLaser.m` 当中进行了拦截规避：
- **顺序依赖**: Connect -> Pre-ignition -> Work -> Lasing (Q-Switch)
- **参数限制**: 电压比、灯频率等核心参数仅在联机但未运行 `Work` 时有效。
- **触发模式与参数联动**:
  - 内时统 (`timing_int`): 灯频率和分频系数均可编辑。
  - 外时统有Q (`timing_ext_q`): 灯频率和分频系数均不可编辑，此时引出的 BNC 外部信号接管调Q，`开调Q`/`关调Q` 按钮被强制禁用。
  - 外时统无Q (`timing_ext_noq`): 灯频率不可编辑，分频系数可编辑。
- **单次触发逻辑**:
  - 当且仅当分频系数为 0、处于 `WORKING` 或 `LASING` 状态、且触发模式**不是**外时统有Q 时，"单次触发"按钮才可从灰色变成可点击，此时普通的 `开调Q`/`关调Q` 按钮被禁用。
  - 状态栏的"单次触发"显示与按钮使能状态同步：条件满足显示"开"，否则显示"关"。
- **特例行为**: 外触发必须先后发送"外部时统开"以及"外部有/无Q"。
