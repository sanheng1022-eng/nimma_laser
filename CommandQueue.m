classdef CommandQueue < handle
    % CommandQueue 优先级命令队列
    
    properties
        normalQueue = {}
        emergencyQueue = {}
    end
    
    methods
        function enqueue(obj, cmdBytes, priority)
            arguments
                obj
                cmdBytes (1,:) uint8
                priority (1,:) char {mustBeMember(priority, {'normal', 'emergency'})} = 'normal'
            end
            
            if strcmp(priority, 'emergency')
                % LIFO
                obj.emergencyQueue = [{cmdBytes}, obj.emergencyQueue];
            else
                % FIFO
                obj.normalQueue{end+1} = cmdBytes;
            end
        end
        
        function cmdBytes = dequeue(obj)
            cmdBytes = [];
            if ~isempty(obj.emergencyQueue)
                cmdBytes = obj.emergencyQueue{1};
                obj.emergencyQueue(1) = [];
            elseif ~isempty(obj.normalQueue)
                cmdBytes = obj.normalQueue{1};
                obj.normalQueue(1) = [];
            end
        end
        
        function flushNormal(obj)
            obj.normalQueue = {};
        end
        
        function emergencyStopSequence(obj)
            % emergencyStopSequence 紧急停止命令序列
            % 清空普通队列并入队: 关调Q -> 停工作 -> 关预燃
            % 注意: 紧急队列为 LIFO (后进先出), 因此按逆序入队以确保出队顺序正确
            obj.flushNormal();
            
            cmdQOff = LaserProtocol.encode(LaserProtocol.CMD_QSWITCH, [0 0 0 0]);
            cmdWorkOff = LaserProtocol.encode(LaserProtocol.CMD_WORK, [0 0 0 0]);
            cmdPreignOff = LaserProtocol.encode(LaserProtocol.CMD_PREIGN, [0 0 0 0]);
            
            % LIFO 出队顺序 = 逆序入队 → 实际发送: QOff → WorkOff → PreignOff ✓
            obj.enqueue(cmdPreignOff, 'emergency');
            obj.enqueue(cmdWorkOff, 'emergency');
            obj.enqueue(cmdQOff, 'emergency');
        end
    end
end