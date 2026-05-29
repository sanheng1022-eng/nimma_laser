classdef ParameterPanel < handle
    % ParameterPanel 参数设置区面板
    
    properties
        VoltageSpinner
        FreqSpinner
        DividerSpinner
        TriggerDropdown
        
        ValueChangedFcn = [] 
        % 回调函数接收: paramName, newValue
    end
    
    methods
        function obj = ParameterPanel(parent)
            gl = uigridlayout(parent, [8 2]);
            gl.RowHeight = repmat({'fit'}, 1, 8);
            gl.ColumnWidth = {'fit', '1x'};
            
            uilabel(gl, 'Text', '电压比 (1-1000):');
            obj.VoltageSpinner = uispinner(gl, 'Limits', [1 1000], 'Step', 1, 'Value', 850, ...
                'ValueChangedFcn', @(src, event) obj.notifyChange('VoltageRatio', event.Value));
            
            uilabel(gl, 'Text', '灯频率 (Hz):');
            obj.FreqSpinner = uispinner(gl, 'Limits', [1 100], 'Step', 1, 'Value', 10, ...
                'ValueChangedFcn', @(src, event) obj.notifyChange('LampFreq', event.Value));
            
            uilabel(gl, 'Text', '分频系数 (0=单次):');
            obj.DividerSpinner = uispinner(gl, 'Limits', [0 100], 'Step', 1, 'Value', 5, ...
                'ValueChangedFcn', @(src, event) obj.notifyChange('QDivider', event.Value));
            
            uilabel(gl, 'Text', '触发模式:');
            obj.TriggerDropdown = uidropdown(gl, ...
                'Items', {'内时统', '外时统(有Q)', '外时统(无Q)'}, ...
                'ItemsData', {'timing_int', 'timing_ext_q', 'timing_ext_noq'}, ...
                'ValueChangedFcn', @(src, event) obj.notifyChange('TriggerMode', event.Value));
                
            warnL = uilabel(gl, 'Text', '⚠ 修改灯频率影响热平衡');
            warnL.Layout.Column = [1 2];
            warnL.FontColor = [0.8 0.4 0];
        end
        
        function notifyChange(obj, paramName, newValue)
            if ~isempty(obj.ValueChangedFcn)
                obj.ValueChangedFcn(paramName, newValue);
            end
        end
        
        function setEnabled(obj, isEn, triggerMode)
            stateStr = 'off';
            if isEn, stateStr = 'on'; end
            obj.VoltageSpinner.Enable = stateStr;
            obj.TriggerDropdown.Enable = stateStr;
            
            if isEn
                switch triggerMode
                    case 'timing_int'
                        obj.FreqSpinner.Enable = 'on';
                        obj.DividerSpinner.Enable = 'on';
                    case 'timing_ext_q'
                        obj.FreqSpinner.Enable = 'off';
                        obj.DividerSpinner.Enable = 'off';
                    case 'timing_ext_noq'
                        obj.FreqSpinner.Enable = 'off';
                        obj.DividerSpinner.Enable = 'on';
                end
            else
                obj.FreqSpinner.Enable = 'off';
                obj.DividerSpinner.Enable = 'off';
            end
        end
        
        function vals = getValues(obj)
            vals.VoltageRatio = obj.VoltageSpinner.Value;
            vals.LampFreq = obj.FreqSpinner.Value;
            vals.QDivider = obj.DividerSpinner.Value;
            vals.TriggerMode = obj.TriggerDropdown.Value;
        end
        
        function setValues(obj, vals)
            obj.VoltageSpinner.Value = vals.voltageRatio;
            obj.FreqSpinner.Value = vals.lampFreq;
            obj.DividerSpinner.Value = vals.qDivider;
            obj.TriggerDropdown.Value = vals.triggerMode;
        end
    end
end