classdef LaserControlGUI < handle
    % LaserControlGUI 主控制器
    
    properties
        UIFigure
        CommPanel
        ParamPanel
        OpPanel
        StatPanel
        SystemLogPanel
        
        Interface
        StateMachine
        CmdQueue
        TimerHeartbeat
        TimerQueue
        TimerDisconnect
        LastRxTime     % 最后一次接收数据的时间戳
    end
    
    methods
        function obj = LaserControlGUI()
            obj.StateMachine = LaserStateMachine();
            obj.CmdQueue = CommandQueue();
            
            obj.createUI();
            
            % Check queues every 100ms
            obj.TimerQueue = timer('ExecutionMode', 'fixedRate', 'Period', 0.1, ...
                'TimerFcn', @(~,~) obj.processQueue());
            start(obj.TimerQueue);
        end
        
        function createUI(obj)
            % =========================================================================
            % UI 布局设计
            % =========================================================================
            % 使用 uifigure 建立主窗口，大小设定为 900x700
            obj.UIFigure = uifigure('Name', 'Nimma 激光器控制软件', 'Position', [100 100 900 700]);
            obj.UIFigure.CloseRequestFcn = @(~,~) obj.onClose(); % 拦截关闭事件，防止异常关机
            
            % 将主界面划分为 3 行 3 列的网格
            % 第 1 行：通信栏（横跨 3 列）
            % 第 2 行：参数区（列1），操作区（列2），状态区（列3）
            % 第 3 行：日志区（横跨 3 列）
            mainGrid = uigridlayout(obj.UIFigure, [3 3]);
            mainGrid.RowHeight = {'fit', '1x', '0.5x'};
            mainGrid.ColumnWidth = {'1.2x', '1x', '1x'};
            
            pComm = uipanel(mainGrid, 'Title', '通信控制');
            pComm.Layout.Row = 1; pComm.Layout.Column = [1 3];
            obj.CommPanel = CommunicationPanel(pComm);
            obj.CommPanel.ConnectFcn = @obj.onConnect;
            obj.CommPanel.DisconnectFcn = @obj.onDisconnectCommand;
            
            pParam = uipanel(mainGrid, 'Title', '参数设置');
            pParam.Layout.Row = 2; pParam.Layout.Column = 1;
            obj.ParamPanel = ParameterPanel(pParam);
            obj.ParamPanel.ValueChangedFcn = @obj.onParameterChanged;
            
            pOp = uipanel(mainGrid, 'Title', '操作控制');
            pOp.Layout.Row = 2; pOp.Layout.Column = 2;
            obj.OpPanel = OperationPanel(pOp);
            obj.OpPanel.OperationFcn = @obj.onOperationCommand;
            
            pStat = uipanel(mainGrid, 'Title', '设备状态');
            pStat.Layout.Row = 2; pStat.Layout.Column = 3;
            obj.StatPanel = StatusPanel(pStat);
            
            pLogPanel = uipanel(mainGrid, 'Title', '系统日志');
            pLogPanel.Layout.Row = 3; pLogPanel.Layout.Column = [1 3];
            obj.SystemLogPanel = LogPanel(pLogPanel);
            
            obj.updateGUI();
        end
        
        function closeUI(obj)
            % =========================================================================
            % UI 退出事件 - 销毁定时器并清空句柄避免内存泄露
            % =========================================================================
            stop(obj.TimerQueue);
            delete(obj.TimerQueue);
            if ~isempty(obj.TimerHeartbeat)
                stop(obj.TimerHeartbeat);
                delete(obj.TimerHeartbeat);
            end
            if ~isempty(obj.TimerDisconnect)
                stop(obj.TimerDisconnect);
                delete(obj.TimerDisconnect);
            end
            if ~isempty(obj.Interface) && obj.Interface.isConnected()
                obj.Interface.disconnect();
            end
            delete(obj.UIFigure);
        end
        
        function onClose(obj)
            if ~strcmp(obj.StateMachine.State, 'DISCONNECTED')
                selection = uiconfirm(obj.UIFigure, '设备正处于连接状态，直接关闭可能导致异常。是否确认关闭？', ...
                    '确认关闭', 'Icon', 'warning');
                if ~strcmp(selection, 'OK')
                    return;
                end
            end
            obj.closeUI();
        end
        
        function onConnect(obj, mode, port)
            selection = uiconfirm(obj.UIFigure, '请确认手控盒已按PC键。', '连接确认', 'Icon', 'info');
            if ~strcmp(selection, 'OK')
                return;
            end
            
            try
                obj.Interface = LaserInterface.createInterface(mode, port);
                obj.Interface.setDataCallback(@obj.onDataReceived);
                
                success = obj.Interface.connect();
                if success
                    obj.SystemLogPanel.log(sprintf('成功连接到设备 (%s)', mode), 'info');
                    obj.CommPanel.setConnected(true);
                    
                    % 记录最开始通信时间
                    obj.LastRxTime = tic;
                    
                    % 初始假设联机命令会自动获得响应，更新状态
                    % 开启心跳
                    obj.TimerHeartbeat = timer('ExecutionMode', 'fixedRate', 'Period', 2.0, ...
                        'TimerFcn', @(~,~) obj.onHeartbeat());
                    start(obj.TimerHeartbeat);
                else
                    obj.SystemLogPanel.log(sprintf('连接失败 (%s)', mode), 'error');
                end
            catch e
                obj.SystemLogPanel.log(sprintf('连接异常: %s', e.message), 'error');
            end
        end
        
        function onDisconnectCommand(obj)
            obj.SystemLogPanel.log('下发 断开 命令...', 'info');
            cmd = LaserProtocol.encode(LaserProtocol.CMD_CONNECT, [0, hex2dec('11'), 0, 0]);
            obj.CmdQueue.enqueue(cmd, 'normal');
            
            % 启动断联超时定时器 (3秒)
            if ~isempty(obj.TimerDisconnect)
                stop(obj.TimerDisconnect);
                delete(obj.TimerDisconnect);
            end
            obj.TimerDisconnect = timer('ExecutionMode', 'singleShot', 'StartDelay', 3.0, ...
                'TimerFcn', @(~,~) obj.forceDisconnect());
            start(obj.TimerDisconnect);
        end
        
        function forceDisconnect(obj)
            if ~strcmp(obj.StateMachine.State, 'DISCONNECTED')
                obj.SystemLogPanel.log('断开命令未收到响应，强制断开并清理资源。', 'warning');
                obj.StateMachine.transition('DISCONNECTED');
                if ~isempty(obj.TimerHeartbeat)
                    stop(obj.TimerHeartbeat);
                    delete(obj.TimerHeartbeat);
                    obj.TimerHeartbeat = [];
                end
                obj.CommPanel.setConnected(false);
                if ~isempty(obj.Interface) && isvalid(obj.Interface)
                    obj.Interface.cleanup();
                end
                obj.updateGUI();
            end
        end
        
        function onParameterChanged(obj, paramName, newValue)
            if ~obj.StateMachine.canSetParameter(paramName, newValue)
                obj.SystemLogPanel.log(sprintf('当前状态无法修改参数: %s', paramName), 'warning');
                % restore value on UI
                obj.ParamPanel.setValues(obj.StateMachine);
                return;
            end
            
            % Generate command
            cmd = [];
            switch paramName
                case 'VoltageRatio'
                    [VIH, VIL] = LaserProtocol.voltageToBytes(newValue);
                    cmd = LaserProtocol.encode(LaserProtocol.CMD_VOLTAGE, [VIH, VIL, 0, 0]);
                case 'LampFreq'
                    cmd = LaserProtocol.encode(LaserProtocol.CMD_FREQ, [0, newValue, 0, 0]);
                case 'QDivider'
                    cmd = LaserProtocol.encode(LaserProtocol.CMD_DIVIDER, [0, newValue, 0, 0]);
                case 'TriggerMode'
                    % 外时统两步
                    cmd1 = LaserProtocol.encode(LaserProtocol.CMD_TIMING, [0, hex2dec('77'), 0, 0]);
                    cmd2 = [];
                    if strcmp(newValue, 'timing_int')
                        cmd1 = LaserProtocol.encode(LaserProtocol.CMD_TIMING, [0, 0, 0, 0]);
                    elseif strcmp(newValue, 'timing_ext_q')
                        cmd2 = LaserProtocol.encode(LaserProtocol.CMD_TIMING, [0, 1, 0, 0]);
                    elseif strcmp(newValue, 'timing_ext_noq')
                        cmd2 = LaserProtocol.encode(LaserProtocol.CMD_TIMING, [0, 2, 0, 0]);
                    end
                    obj.CmdQueue.enqueue(cmd1, 'normal');
                    if ~isempty(cmd2)
                        obj.CmdQueue.enqueue(cmd2, 'normal');
                    end
                    return;
            end
            if ~isempty(cmd)
                obj.CmdQueue.enqueue(cmd, 'normal');
            end
        end
        
        function onOperationCommand(obj, opName)
            if strcmp(opName, 'EmergencyStop')
                obj.SystemLogPanel.log('触发紧急停止！', 'warning');
                obj.CmdQueue.emergencyStopSequence();
                return;
            end
            
            cmd = [];
            switch opName
                case 'PreignOn'
                    ansStr = uiconfirm(obj.UIFigure, '确认开启预燃？', '操作确认');
                    if strcmp(ansStr, 'OK')
                        cmd = LaserProtocol.encode(LaserProtocol.CMD_PREIGN, [0, hex2dec('55'), 0, 0]);
                    end
                case 'PreignOff'
                    cmd = LaserProtocol.encode(LaserProtocol.CMD_PREIGN, [0, 0, 0, 0]);
                case 'WorkOn'
                    ansStr = uiconfirm(obj.UIFigure, '确认开启工作（开始闪频）？', '操作确认');
                    if strcmp(ansStr, 'OK')
                        cmd = LaserProtocol.encode(LaserProtocol.CMD_WORK, [0, hex2dec('66'), 0, 0]);
                    end
                case 'WorkOff'
                    cmd = LaserProtocol.encode(LaserProtocol.CMD_WORK, [0, 0, 0, 0]);
                case 'QSwitchOn'
                    ansStr = uiconfirm(obj.UIFigure, '确认开启调Q（开始出光）？', '操作确认');
                    if strcmp(ansStr, 'OK')
                        cmd = LaserProtocol.encode(LaserProtocol.CMD_QSWITCH, [0, hex2dec('bb'), 0, 0]);
                    end
                case 'QSwitchOff'
                    cmd = LaserProtocol.encode(LaserProtocol.CMD_QSWITCH, [0, 0, 0, 0]);
                case 'SingleShotExec'
                    cmd = LaserProtocol.encode(LaserProtocol.CMD_WORK, [0, hex2dec('11'), 0, 0]);
            end
            
            if ~isempty(cmd)
                obj.CmdQueue.enqueue(cmd, 'normal');
            end
        end
        
        function processQueue(obj)
            % =========================================================================
            % 指令发送队列 (0.1秒心跳) - 保证指令有序下发，防止串口粘包拥堵
            % =========================================================================
            if isempty(obj.Interface) || ~obj.Interface.isConnected()
                return;
            end
            
            cmd = obj.CmdQueue.dequeue();
            if ~isempty(cmd)
                obj.Interface.sendCommand(cmd);
                % Log TX 记录十六进制发送数据
                hexStr = sprintf('%02X ', cmd);
                obj.SystemLogPanel.log(sprintf('TX: %s', hexStr), 'hex');
            end
        end
        
        function onDataReceived(obj, bytes)
            % =========================================================================
            % 接收数据回调 - 在底层接口获取一条定长帧后触发
            % =========================================================================
            % 刷新最后时间戳
            obj.LastRxTime = tic;
            
            % 记录接收的十六进制原始数据
            hexStr = sprintf('%02X ', bytes);
            obj.SystemLogPanel.log(sprintf('RX: %s', hexStr), 'hex');
            
            try
                % 将原始字节通过协议层解析为有意义的事件名称
                res = LaserProtocol.parseResponse(bytes);
                
                % Update state machine 更新内存状态机
                switch res.type
                    case 'connect_ack'
                        if strcmp(obj.StateMachine.State, 'DISCONNECTED')
                            obj.StateMachine.transition('CONNECTED');
                        end
                        obj.StateMachine.VoltageRatio = res.params.voltage;
                        obj.StateMachine.LampFreq = res.params.freq;
                    case 'disconnect_ack'
                        % Stop disconnect timeout timer if active
                        if ~isempty(obj.TimerDisconnect)
                            stop(obj.TimerDisconnect);
                            delete(obj.TimerDisconnect);
                            obj.TimerDisconnect = [];
                        end
                        
                        obj.StateMachine.transition('DISCONNECTED');
                        if ~isempty(obj.TimerHeartbeat)
                            stop(obj.TimerHeartbeat);
                            delete(obj.TimerHeartbeat);
                            obj.TimerHeartbeat = [];
                        end
                        obj.CommPanel.setConnected(false);
                        % 调用接口的统一资源清理方法，避免泄露并维持抽象
                        obj.Interface.cleanup();
                    case 'voltage_ack'
                        obj.StateMachine.VoltageRatio = res.params.voltage;
                    case 'divider_ack'
                        obj.StateMachine.QDivider = res.params.divider;
                    case 'freq_ack'
                        obj.StateMachine.LampFreq = res.params.freq;
                    case 'timing_int_ack'
                        obj.StateMachine.TriggerMode = 'timing_int';
                    case 'timing_ext_q_ack'
                        obj.StateMachine.TriggerMode = 'timing_ext_q';
                    case 'timing_ext_noq_ack'
                        obj.StateMachine.TriggerMode = 'timing_ext_noq';
                    case 'preign_on_ack'
                        if obj.StateMachine.canTransition('PREIGNITION')
                            obj.StateMachine.transition('PREIGNITION');
                        end
                    case 'preign_off_ack'
                        if obj.StateMachine.canTransition('CONNECTED')
                            obj.StateMachine.transition('CONNECTED');
                        end
                    case 'work_on_ack'
                        if obj.StateMachine.canTransition('WORKING')
                            obj.StateMachine.transition('WORKING');
                        end
                    case 'work_off_ack'
                        if obj.StateMachine.canTransition('PREIGNITION')
                            obj.StateMachine.transition('PREIGNITION');
                        end
                    case 'qswitch_on_ack'
                        if obj.StateMachine.canTransition('LASING')
                            obj.StateMachine.transition('LASING');
                        end
                    case 'qswitch_off_ack'
                        if obj.StateMachine.canTransition('WORKING')
                            obj.StateMachine.transition('WORKING');
                        end
                    case 'single_on_ack'
                        obj.StateMachine.SingleShotEnabled = true;
                    case 'single_off_ack'
                        obj.StateMachine.SingleShotEnabled = false;
                    case 'fault'
                        % 若激光器上报水流或门禁异常，立刻转移到 FAULT 错误拦截状态并弹出告警
                        obj.StateMachine.transition('FAULT');
                        obj.StateMachine.FaultType = res.params.faultType;
                        uialert(obj.UIFigure, sprintf('设备发生故障: %s', res.params.faultType), '故障报警', 'Icon', 'error');
                end
                
                % Update GUI safely
                obj.updateGUI();
            catch e
                obj.SystemLogPanel.log(sprintf('解析响应失败: %s', e.message), 'error');
            end
        end
        
        function onHeartbeat(obj)
            % 检查是否心跳超时 (如 6 秒未收到任何数据)
            if ~isempty(obj.LastRxTime)
                if toc(obj.LastRxTime) > 6.0
                    obj.SystemLogPanel.log('通信超时，未能收到设备反馈/心跳！', 'error');
                    uialert(obj.UIFigure, '与设备通信超时（长于6秒）。连接将被断开。', '通信超时', 'Icon', 'error');
                    obj.forceDisconnect();
                    return;
                end
            end
            
            % 下发联机命令作为心跳及状态查询
            % 联机下传响应 (CMD_CONNECT [0,0,0,0]) 包含电压和频率，适合做状态轮询并防止掉线
            if ~isempty(obj.Interface) && obj.Interface.isConnected()
                cmd = LaserProtocol.encode(LaserProtocol.CMD_CONNECT, [0, 0, 0, 0]);
                obj.CmdQueue.enqueue(cmd, 'normal');
            end
        end
        
        function updateGUI(obj)
            % =========================================================================
            % UI 统一刷新 - 根据状态机提取当前快照，推送到各个面板 UI 控件
            % =========================================================================
            summary.state = obj.StateMachine.State;
            summary.voltageRatio = obj.StateMachine.VoltageRatio;
            summary.lampFreq = obj.StateMachine.LampFreq;
            summary.qDivider = obj.StateMachine.QDivider;
            summary.triggerMode = obj.StateMachine.TriggerMode;
            summary.singleShotEnabled = obj.StateMachine.SingleShotEnabled;
            summary.faultType = obj.StateMachine.FaultType;
            
            % 更新显示面板的文本与颜色
            obj.StatPanel.updateStatus(summary);
            
            % 更新操作按钮的锁定使能状态
            obj.OpPanel.updateButtonStates(summary);
            
            % 更新参数面板内的数字
            obj.ParamPanel.setValues(summary);
            
            % 参数框是否允许交互输入（仅在 CONNECTED 与 PREIGNITION 解锁）
            if ismember(obj.StateMachine.State, {'CONNECTED', 'PREIGNITION'})
                obj.ParamPanel.setEnabled(true, obj.StateMachine.TriggerMode);
            else
                obj.ParamPanel.setEnabled(false, obj.StateMachine.TriggerMode);
            end
        end
    end
end