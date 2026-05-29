classdef (Abstract) LaserInterface < handle
    % LaserInterface 通信接口抽象类
    
    properties
        DataCallback = []
    end
    
    methods (Abstract)
        success = connect(obj, varargin)
        disconnect(obj)
        sendCommand(obj, bytes)
        connected = isConnected(obj)
        cleanup(obj)
    end
    
    methods
        function setDataCallback(obj, callback)
            obj.DataCallback = callback;
        end
        
        function onDataReceived(obj, bytes)
            if ~isempty(obj.DataCallback)
                obj.DataCallback(bytes);
            end
        end
    end
    
    methods (Static)
        function interface = createInterface(mode, varargin)
            if strcmpi(mode, 'serial')
                interface = SerialLaserInterface(varargin{:});
            elseif strcmpi(mode, 'simulator')
                interface = SimulatedLaserInterface();
            else
                error('Unknown interface mode');
            end
        end
    end
end