classdef SimulatedLaserInterface < LaserInterface
    % SimulatedLaserInterface 进程内模拟接口实现
    
    properties
        SimLaser
        ConnectedStatus = false
    end
    
    methods
        function obj = SimulatedLaserInterface()
            obj.SimLaser = SimulatedLaser();
            obj.SimLaser.DataCallback = @(bytes) obj.onDataReceived(bytes);
        end
        
        function success = connect(obj, ~)
            bytes = LaserProtocol.encode(LaserProtocol.CMD_CONNECT, [0, 0, 0, 0]);
            obj.SimLaser.processCommand(bytes);
            obj.ConnectedStatus = true;
            success = true;
        end
        
        function disconnect(obj)
            % 这里不再向模拟器发物理指令(因为GUI的指令队列已经发了 `11` 命令导致状态翻转)
            % 如果这里重复发会因模拟器的死循环回调引发栈溢出
            obj.ConnectedStatus = false;
        end
        
        function sendCommand(obj, bytes)
            if obj.ConnectedStatus
                % 使用 timer 异步执行，避免 pause() 阻塞 UI 线程
                t = timer('ExecutionMode', 'singleShot', 'StartDelay', 0.01);
                t.TimerFcn = @(~,~) obj.SimLaser.processCommand(bytes);
                t.StopFcn = @(src, ~) delete(src);
                start(t);
            end
        end
        
        function connected = isConnected(obj)
            connected = obj.ConnectedStatus;
        end
        
        function cleanup(obj)
            obj.ConnectedStatus = false;
        end
        
        function status = getStatus(obj)
            status = obj.SimLaser.getStatusSummary();
        end
    end
end