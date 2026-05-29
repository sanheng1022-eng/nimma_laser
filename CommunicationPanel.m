classdef CommunicationPanel < handle
    % CommunicationPanel 通信控制区面板
    
    properties
        PortDropdown
        ModeDropdown
        BtnConnect
        BtnDisconnect
        LampStatus
        
        ConnectFcn = []
        DisconnectFcn = []
    end
    
    methods
        function obj = CommunicationPanel(parent)
            gl = uigridlayout(parent, [1 6]);
            gl.ColumnWidth = {'fit','fit','fit','fit','fit','1x'};
            
            uilabel(gl, 'Text', '模式:');
            obj.ModeDropdown = uidropdown(gl, 'Items', {'模拟器', '串口'}, ...
                'ItemsData', {'simulator', 'serial'});
                
            uilabel(gl, 'Text', '串口:');
            obj.PortDropdown = uidropdown(gl, 'Items', {'COM1', 'COM2'});
            
            obj.BtnConnect = uibutton(gl, 'Text', '联机', 'ButtonPushedFcn', @(~,~) obj.notifyConnect());
            obj.BtnDisconnect = uibutton(gl, 'Text', '断开', 'Enable', 'off', 'ButtonPushedFcn', @(~,~) obj.notifyDisconnect());
            
            hGrid = uigridlayout(gl, [1 2], 'Padding', [0 0 0 0], 'ColumnWidth', {'fit', 'fit'});
            obj.LampStatus = uilamp(hGrid, 'Color', 0.5*[1 1 1]);
            uilabel(hGrid, 'Text', '通信状态');
            
            obj.refreshPorts();
        end
        
        function refreshPorts(obj)
            try
                ports = serialportlist("available");
                if isempty(ports)
                    ports = ["无可用串口"];
                end
                obj.PortDropdown.Items = cellstr(ports);
            catch
                % Failed to list
            end
        end
        
        function notifyConnect(obj)
            mode = obj.ModeDropdown.Value;
            port = obj.PortDropdown.Value;
            if ~isempty(obj.ConnectFcn)
                obj.ConnectFcn(mode, port);
            end
        end
        
        function notifyDisconnect(obj)
            if ~isempty(obj.DisconnectFcn)
                obj.DisconnectFcn();
            end
        end
        
        function setConnected(obj, isConn)
            if isConn
                obj.BtnConnect.Enable = 'off';
                obj.BtnDisconnect.Enable = 'on';
                obj.ModeDropdown.Enable = 'off';
                obj.PortDropdown.Enable = 'off';
                obj.LampStatus.Color = [0 1 0];
            else
                obj.BtnConnect.Enable = 'on';
                obj.BtnDisconnect.Enable = 'off';
                obj.ModeDropdown.Enable = 'on';
                obj.PortDropdown.Enable = 'on';
                obj.LampStatus.Color = 0.5*[1 1 1];
            end
        end
    end
end