classdef OperationPanel < handle
    % OperationPanel 操作控制区面板
    
    properties
        BtnPreignOn
        BtnPreignOff
        BtnWorkOn
        BtnWorkOff
        BtnQSwitchOn
        BtnQSwitchOff
        BtnSingleShotExec
        BtnEmergency
        
        OperationFcn = []
    end
    
    methods
        function obj = OperationPanel(parent)
            gl = uigridlayout(parent, [5 2]);
            gl.RowHeight = {'fit','fit','fit','fit','fit'};
            gl.ColumnWidth = {'1x', '1x'};
            
            obj.BtnPreignOn = uibutton(gl, 'Text', '开预燃', ...
                'ButtonPushedFcn', @(~,~) obj.notifyOp('PreignOn'));
            obj.BtnPreignOff = uibutton(gl, 'Text', '关预燃', ...
                'ButtonPushedFcn', @(~,~) obj.notifyOp('PreignOff'));
                
            obj.BtnWorkOn = uibutton(gl, 'Text', '开工作', ...
                'ButtonPushedFcn', @(~,~) obj.notifyOp('WorkOn'));
            obj.BtnWorkOff = uibutton(gl, 'Text', '停工作', ...
                'ButtonPushedFcn', @(~,~) obj.notifyOp('WorkOff'));
                
            obj.BtnQSwitchOn = uibutton(gl, 'Text', '开调Q', ...
                'ButtonPushedFcn', @(~,~) obj.notifyOp('QSwitchOn'));
            obj.BtnQSwitchOff = uibutton(gl, 'Text', '关调Q', ...
                'ButtonPushedFcn', @(~,~) obj.notifyOp('QSwitchOff'));
                
            obj.BtnSingleShotExec = uibutton(gl, 'Text', '单次触发', ...
                'ButtonPushedFcn', @(~,~) obj.notifyOp('SingleShotExec'));
            obj.BtnSingleShotExec.Layout.Column = [1 2];
            
            obj.BtnEmergency = uibutton(gl, 'Text', '紧急停止', ...
                'BackgroundColor', [0.9 0.2 0.2], 'FontColor', [1 1 1], 'FontWeight', 'bold', ...
                'ButtonPushedFcn', @(~,~) obj.notifyOp('EmergencyStop'));
            obj.BtnEmergency.Layout.Column = [1 2];
        end
        
        function notifyOp(obj, opName)
            if ~isempty(obj.OperationFcn)
                obj.OperationFcn(opName);
            end
        end
        
        function updateButtonStates(obj, stateInfo)
            smState = stateInfo.state;
            
            isConn = ~strcmp(smState, 'DISCONNECTED') && ~strcmp(smState, 'FAULT');
            
            obj.BtnPreignOn.Enable = obj.onOff(strcmp(smState, 'CONNECTED'));
            obj.BtnPreignOff.Enable = obj.onOff(strcmp(smState, 'PREIGNITION'));
            
            obj.BtnWorkOn.Enable = obj.onOff(strcmp(smState, 'PREIGNITION'));
            obj.BtnWorkOff.Enable = obj.onOff(strcmp(smState, 'WORKING'));
            
            % 当分频系数为0(单次触发模式)时，正常的"调Q"开关应该被禁用
            % 当触发模式为"外时统(有Q)"时，同样不允许点击"开调Q"和"关调Q"
            canQSwitchOn = strcmp(smState, 'WORKING') && (stateInfo.qDivider ~= 0) && ~strcmp(stateInfo.triggerMode, 'timing_ext_q');
            canQSwitchOff = strcmp(smState, 'LASING') && ~strcmp(stateInfo.triggerMode, 'timing_ext_q');
            
            obj.BtnQSwitchOn.Enable = obj.onOff(canQSwitchOn);
            obj.BtnQSwitchOff.Enable = obj.onOff(canQSwitchOff);
            
            % 当且仅当"分频系数"为0的时候，且"开预燃"，"开工作"，"单次触发"按钮能点击。
            % 在"外时统(有Q)"触发模式下，不允许使用单次触发按钮。
            canSingleShot = (stateInfo.qDivider == 0) && ismember(smState, {'WORKING', 'LASING'}) ...
                && ~strcmp(stateInfo.triggerMode, 'timing_ext_q');
            obj.BtnSingleShotExec.Enable = obj.onOff(canSingleShot);
            
            obj.BtnEmergency.Enable = obj.onOff(~strcmp(smState, 'DISCONNECTED'));
        end
        
        function out = onOff(~, val)
            if val, out = 'on'; else, out = 'off'; end
        end
    end
end