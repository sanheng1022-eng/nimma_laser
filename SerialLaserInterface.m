classdef SerialLaserInterface < LaserInterface
    % SerialLaserInterface 真机串口实现
    
    properties
        Port
        BaudRate = 19200
        ConnectedStatus = false
    end
    
    methods
        function obj = SerialLaserInterface(portName)
            obj.Port = portName;
        end
        
        function success = connect(obj, varargin)
            try
                obj.Port = serialport(obj.Port, obj.BaudRate, 'Parity', 'none', 'DataBits', 8, 'StopBits', 1, 'Timeout', 2);
                configureCallback(obj.Port, "byte", 10, @(~,~) obj.readReady());
                
                % Send connection command
                cmd = LaserProtocol.encode(LaserProtocol.CMD_CONNECT, [0 0 0 0]);
                write(obj.Port, cmd, "uint8");
                obj.ConnectedStatus = true;
                success = true;
            catch e
                warning('SerialLaserInterface:ConnectFailed', '连接失败: %s', e.message);
                success = false;
            end
        end
        
        function disconnect(obj)
            if obj.ConnectedStatus
                try
                    obj.ConnectedStatus = false;
                    obj.Port = []; % 释放占用端口 (注：真正的断开指令已经由队列发出)
                catch
                end
            end
        end
        
        function sendCommand(obj, bytes)
            if obj.ConnectedStatus && ~isempty(obj.Port)
                try
                    write(obj.Port, bytes, "uint8");
                catch e
                    warning('SerialLaserInterface:SendError', '发送失败: %s', e.message);
                end
            end
        end
        
        function connected = isConnected(obj)
            connected = obj.ConnectedStatus;
        end
        
        function cleanup(obj)
            obj.ConnectedStatus = false;
            if isobject(obj.Port) || ~isempty(obj.Port)
                try
                    configureCallback(obj.Port, "off");
                catch
                end
                delete(obj.Port);
                obj.Port = [];
            end
        end
        
        function readReady(obj)
            if obj.ConnectedStatus && ~isempty(obj.Port) && obj.Port.NumBytesAvailable >= 10
                bytes = read(obj.Port, 10, "uint8");
                obj.onDataReceived(bytes);
            end
        end
    end
end