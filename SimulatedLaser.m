classdef SimulatedLaser < handle
    % SimulatedLaser 核心模拟器
    
    properties
        StateMachine
        ResponseDelay = 0.05
        PreignitionDelay = 0.3
        WorkDelay = 0.2
        DataCallback = []
    end
    
    methods
        function obj = SimulatedLaser()
            obj.StateMachine = LaserStateMachine();
        end
        
        function responseBytes = processCommand(obj, cmdBytes)
            try
                req = LaserProtocol.decode(cmdBytes);
            catch
                responseBytes = [];
                return; % Ignore invalid commands entirely or return garbled? We just return empty.
            end
            
            responseBytes = [];
            sm = obj.StateMachine;
            
            % Simulate delay
            pause(obj.ResponseDelay);
            
            switch req.cmd
                case LaserProtocol.CMD_CONNECT
                    if req.data2 == 0
                        % Connect or Heartbeat
                        if strcmp(sm.State, 'DISCONNECTED')
                            if sm.canTransition('CONNECTED')
                                sm.transition('CONNECTED');
                            end
                        end
                        [VIH, VIL] = LaserProtocol.voltageToBytes(sm.VoltageRatio);
                        responseBytes = LaserProtocol.encode(req.cmd, [VIH, VIL, 0, sm.LampFreq]);
                    elseif req.data2 == hex2dec('11')
                        % Disconnect
                        sm.transition('DISCONNECTED');
                        responseBytes = LaserProtocol.encode(req.cmd, [0, hex2dec('11'), 0, 0]);
                    end
                    
                case LaserProtocol.CMD_VOLTAGE
                    if sm.canSetParameter('VoltageRatio', [])
                        ratio = LaserProtocol.bytesToVoltage(req.data1, req.data2);
                        sm.VoltageRatio = ratio;
                        [VIH, VIL] = LaserProtocol.voltageToBytes(sm.VoltageRatio);
                        responseBytes = LaserProtocol.encode(req.cmd, [VIH, VIL, 0, 0]);
                    end
                    
                case LaserProtocol.CMD_DIVIDER
                    if sm.canSetParameter('QDivider', [])
                        sm.QDivider = req.data2;
                        responseBytes = LaserProtocol.encode(req.cmd, [0, sm.QDivider, 0, 0]);
                    end
                    
                case LaserProtocol.CMD_FREQ
                    if sm.canSetParameter('LampFreq', [])
                        sm.LampFreq = req.data2;
                        responseBytes = LaserProtocol.encode(req.cmd, [0, sm.LampFreq, 0, 0]);
                    end
                    
                case LaserProtocol.CMD_PREIGN
                    if req.data2 == hex2dec('55')
                        if sm.canTransition('PREIGNITION')
                            pause(obj.PreignitionDelay);
                            sm.transition('PREIGNITION');
                            responseBytes = LaserProtocol.encode(req.cmd, [0, hex2dec('55'), 0, 0]);
                        end
                    elseif req.data2 == 0
                        if sm.canTransition('CONNECTED')
                            sm.transition('CONNECTED');
                            responseBytes = LaserProtocol.encode(req.cmd, [0, 0, 0, 0]);
                        end
                    end
                    
                case LaserProtocol.CMD_WORK
                    if req.data2 == hex2dec('66')
                        if sm.canTransition('WORKING')
                            pause(obj.WorkDelay);
                            sm.transition('WORKING');
                            responseBytes = LaserProtocol.encode(req.cmd, [0, hex2dec('66'), 0, 0]);
                        end
                    elseif req.data2 == 0
                        if sm.canTransition('PREIGNITION')
                            sm.transition('PREIGNITION');
                            responseBytes = LaserProtocol.encode(req.cmd, [0, 0, 0, 0]);
                        end
                    elseif req.data2 == hex2dec('11')
                        if strcmp(sm.State, 'WORKING') && sm.SingleShotEnabled
                            responseBytes = LaserProtocol.encode(req.cmd, [0, hex2dec('11'), 0, 0]);
                        end
                    end
                    
                case LaserProtocol.CMD_TIMING
                    if sm.canSetParameter('TriggerMode', [])
                        if req.data2 == hex2dec('77')
                            responseBytes = LaserProtocol.encode(req.cmd, [0, hex2dec('77'), 0, 0]);
                        elseif req.data2 == 0
                            sm.TriggerMode = 'timing_int';
                            responseBytes = LaserProtocol.encode(req.cmd, [0, 0, 0, 0]);
                        elseif req.data2 == 1
                            sm.TriggerMode = 'timing_ext_q';
                            responseBytes = LaserProtocol.encode(req.cmd, [0, 1, 0, 0]);
                        elseif req.data2 == 2
                            sm.TriggerMode = 'timing_ext_noq';
                            responseBytes = LaserProtocol.encode(req.cmd, [0, 2, 0, 0]);
                        end
                    end
                    
                case LaserProtocol.CMD_SINGLE
                    if sm.canSetParameter('SingleShotEnabled', [])
                        if req.data2 == hex2dec('aa')
                            sm.SingleShotEnabled = true;
                            responseBytes = LaserProtocol.encode(req.cmd, [0, hex2dec('aa'), 0, 0]);
                        elseif req.data2 == 0
                            sm.SingleShotEnabled = false;
                            responseBytes = LaserProtocol.encode(req.cmd, [0, 0, 0, 0]);
                        end
                    end
                    
                case LaserProtocol.CMD_QSWITCH
                    if req.data2 == hex2dec('bb')
                        if sm.canTransition('LASING')
                            sm.transition('LASING');
                            responseBytes = LaserProtocol.encode(req.cmd, [0, hex2dec('bb'), 0, 0]);
                        end
                    elseif req.data2 == 0
                        if sm.canTransition('WORKING')
                            sm.transition('WORKING');
                            responseBytes = LaserProtocol.encode(req.cmd, [0, 0, 0, 0]);
                        end
                    end
            end
            
            % 发送数据回调
            if ~isempty(responseBytes) && ~isempty(obj.DataCallback)
                obj.DataCallback(responseBytes);
            end
        end
        
        function injectFault(obj, faultType)
            obj.StateMachine.transition('FAULT');
            if strcmp(faultType, 'water')
                code = 1;
            else
                code = 2;
            end
            bytes = LaserProtocol.encode(LaserProtocol.CMD_FAULT, [0, code, 0, 0]);
            obj.StateMachine.FaultType = faultType;
            if ~isempty(obj.DataCallback)
                obj.DataCallback(bytes);
            end
        end
        
        function clearFault(obj)
            if strcmp(obj.StateMachine.State, 'FAULT')
                obj.StateMachine.transition('CONNECTED');
                obj.StateMachine.FaultType = '';
            end
        end
        
        function summary = getStatusSummary(obj)
            summary.state = obj.StateMachine.State;
            summary.voltageRatio = obj.StateMachine.VoltageRatio;
            summary.lampFreq = obj.StateMachine.LampFreq;
            summary.qDivider = obj.StateMachine.QDivider;
            summary.triggerMode = obj.StateMachine.TriggerMode;
            summary.singleShotEnabled = obj.StateMachine.SingleShotEnabled;
            summary.faultType = obj.StateMachine.FaultType;
        end
    end
end