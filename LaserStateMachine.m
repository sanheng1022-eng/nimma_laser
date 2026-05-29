classdef LaserStateMachine < handle
    % LaserStateMachine 激光器状态机
    
    properties
        State = 'DISCONNECTED' % DISCONNECTED, CONNECTED, PREIGNITION, WORKING, LASING, FAULT
        VoltageRatio = 850
        LampFreq = 10
        QDivider = 5
        TriggerMode = 'timing_int' % timing_int, timing_ext_q, timing_ext_noq
        SingleShotEnabled = false
        FaultType = ''
    end
    
    methods
        function obj = LaserStateMachine()
        end
        
        function valid = canTransition(obj, newState)
            valid = false;
            switch obj.State
                case 'DISCONNECTED'
                    if strcmp(newState, 'CONNECTED')
                        valid = true;
                    end
                case 'CONNECTED'
                    if ismember(newState, {'PREIGNITION', 'DISCONNECTED', 'FAULT'})
                        valid = true;
                    end
                case 'PREIGNITION'
                    if ismember(newState, {'WORKING', 'CONNECTED', 'FAULT'})
                        valid = true; % CONNECTED 意味着关预燃
                    end
                case 'WORKING'
                    if ismember(newState, {'LASING', 'PREIGNITION', 'FAULT'})
                        valid = true; % PREIGNITION 意味着停工作
                    end
                case 'LASING'
                    if ismember(newState, {'WORKING', 'FAULT'})
                        valid = true; % WORKING 意味着关调Q
                    end
                case 'FAULT'
                    if strcmp(newState, 'CONNECTED')
                        valid = true; % 故障复位
                    end
            end
            % 任何状态都可以直接断开？在实际上应该是正常顺序，但断开响应可以发生
            if strcmp(newState, 'DISCONNECTED') && ~strcmp(obj.State, 'DISCONNECTED')
                valid = true;
            end
            % 任何状态都可能发生故障
            if strcmp(newState, 'FAULT') && ~strcmp(obj.State, 'DISCONNECTED')
                valid = true;
            end
        end
        
        function transition(obj, newState)
            if strcmp(obj.State, newState)
                return;
            end
            
            if obj.canTransition(newState)
                obj.State = newState;
            else
                error('LaserStateMachine:InvalidTransition', ...
                    '非法状态转移: %s -> %s', obj.State, newState);
            end
        end
        
        function valid = canSetParameter(obj, paramName, ~)
            valid = false;
            switch paramName
                case {'VoltageRatio', 'LampFreq', 'QDivider', 'TriggerMode'}
                    % 这些参数仅在 CONNECTED 或 PREIGNITION 下可修改
                    if ismember(obj.State, {'CONNECTED', 'PREIGNITION'})
                        valid = true;
                    end
                case 'SingleShotEnabled'
                    if ismember(obj.State, {'CONNECTED', 'PREIGNITION'}) % 单次开/关通常也是在工作前设置
                        valid = true;
                    end
            end
        end
    end
end