classdef StatusPanel < handle
    % StatusPanel 状态显示区面板
    
    properties
        LampControl
        StateLabel
        VoltageLabel
        FreqLabel
        DividerLabel
        OutputFreqLabel
        TriggerModeLabel
        SingleShotLabel
    end
    
    methods
        function obj = StatusPanel(parent)
            gl = uigridlayout(parent, [7 2]);
            gl.RowHeight = repmat({'fit'}, 1, 7);
            gl.ColumnWidth = {'fit', '1x'};
            
            uilabel(gl, 'Text', '设备状态:');
            hGrid = uigridlayout(gl, [1 2], 'Padding', [0 0 0 0], 'ColumnWidth', {'fit', 'fit'});
            obj.LampControl = uilamp(hGrid, 'Color', 0.5*[1 1 1]);
            obj.StateLabel = uilabel(hGrid, 'Text', '已断开');
            
            uilabel(gl, 'Text', '当前电压比:');
            obj.VoltageLabel = uilabel(gl, 'Text', '-');
            
            uilabel(gl, 'Text', '灯频率:');
            obj.FreqLabel = uilabel(gl, 'Text', '- Hz');
            
            uilabel(gl, 'Text', '分频系数:');
            obj.DividerLabel = uilabel(gl, 'Text', '-');
            
            uilabel(gl, 'Text', '实际出光频率:');
            obj.OutputFreqLabel = uilabel(gl, 'Text', '- Hz');
            
            uilabel(gl, 'Text', '触发模式:');
            obj.TriggerModeLabel = uilabel(gl, 'Text', '-');
            
            uilabel(gl, 'Text', '单次触发:');
            obj.SingleShotLabel = uilabel(gl, 'Text', '关');
        end
        
        function updateStatus(obj, stateInfo)
            % stateInfo: 来自状态机快照
            
            % Update Lamp
            switch stateInfo.state
                case 'DISCONNECTED'
                    obj.LampControl.Color = 0.5*[1 1 1];
                    obj.StateLabel.Text = '已断开';
                case 'CONNECTED'
                    obj.LampControl.Color = [1 1 0]; % Yellow
                    obj.StateLabel.Text = '已联机';
                case 'PREIGNITION'
                    obj.LampControl.Color = [1 0.5 0]; % Orange
                    obj.StateLabel.Text = '预燃中';
                case 'WORKING'
                    obj.LampControl.Color = [0.5 1 0.5]; % Light Green
                    obj.StateLabel.Text = '工作中';
                case 'LASING'
                    obj.LampControl.Color = [0 1 0]; % Green
                    obj.StateLabel.Text = '出光中 (调Q)';
                case 'FAULT'
                    obj.LampControl.Color = [1 0 0]; % Red
                    obj.StateLabel.Text = sprintf('故障: %s', stateInfo.faultType);
            end
            
            obj.VoltageLabel.Text = sprintf('%d', stateInfo.voltageRatio);
            obj.FreqLabel.Text = sprintf('%d Hz', stateInfo.lampFreq);
            obj.DividerLabel.Text = sprintf('%d', stateInfo.qDivider);
            
            if stateInfo.qDivider == 0
                obj.OutputFreqLabel.Text = '单次模式';
            else
                outF = stateInfo.lampFreq / stateInfo.qDivider;
                obj.OutputFreqLabel.Text = sprintf('%.2f Hz', outF);
            end
            
            switch stateInfo.triggerMode
                case 'timing_int'
                    obj.TriggerModeLabel.Text = '内时统';
                case 'timing_ext_q'
                    obj.TriggerModeLabel.Text = '外时统 (有Q)';
                case 'timing_ext_noq'
                    obj.TriggerModeLabel.Text = '外时统 (无Q)';
            end
            
            % 设备状态栏中的"单次触发"只有在"单次触发"按钮从灰色状态变成可以点击状态时，才更新"单次触发：开"
            % (分频系数为0, 且处于 WORKING/LASING, 且不能是外时统(有Q)模式)
            canSingleShot = (stateInfo.qDivider == 0) && ismember(stateInfo.state, {'WORKING', 'LASING'}) ...
                && ~strcmp(stateInfo.triggerMode, 'timing_ext_q');
            if canSingleShot
                obj.SingleShotLabel.Text = '开';
            else
                obj.SingleShotLabel.Text = '关';
            end
        end
    end
end