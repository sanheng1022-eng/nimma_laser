classdef LogPanel < handle
    % LogPanel 日志区面板
    
    properties
        TextArea
    end
    
    methods
        function obj = LogPanel(parent)
            gl = uigridlayout(parent, [1 1]);
            gl.RowHeight = {'1x'};
            gl.ColumnWidth = {'1x'};
            
            obj.TextArea = uitextarea(gl);
            obj.TextArea.Editable = 'off';
            obj.TextArea.FontName = 'Consolas';
        end
        
        function log(obj, message, type)
            arguments
                obj
                message char
                type char {mustBeMember(type, {'info', 'warning', 'error', 'hex'})} = 'info'
            end
            
            timestamp = datestr(now, 'HH:MM:SS.FFF');
            prefix = '';
            switch type
                case 'info'
                    prefix = '[INFO]';
                case 'warning'
                    prefix = '[WARN]';
                case 'error'
                    prefix = '[ERR ]';
                case 'hex'
                    prefix = '[HEX ]';
            end
            
            newLine = sprintf('%s %s %s', timestamp, prefix, message);
            
            currentText = obj.TextArea.Value;
            if isempty(currentText) || (iscell(currentText) && isempty(currentText{1}))
                obj.TextArea.Value = {newLine};
            else
                currentText{end+1} = newLine;
                % Keep last 500 lines to avoid memory issue
                if length(currentText) > 500
                    currentText = currentText(end-499:end);
                end
                obj.TextArea.Value = currentText;
                scroll(obj.TextArea, 'bottom');
            end
        end
    end
end