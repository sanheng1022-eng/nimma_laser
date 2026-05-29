classdef LaserProtocol
    % LaserProtocol 激光器串口协议编解码类
    % 提供静态方法处理命令构造和响应解析
    
    properties (Constant)
        % 帧格式常量
        FRAME_HEAD = uint8(1);
        FRAME_TAIL = uint8([204, 51, 195, 60]); % [0xCC, 0x33, 0xC3, 0x3C]
        FRAME_LENGTH = 10;
        
        % 命令码常量
        CMD_CONNECT = uint8(hex2dec('11'));
        CMD_VOLTAGE = uint8(hex2dec('22'));
        CMD_DIVIDER = uint8(hex2dec('33'));
        CMD_FREQ    = uint8(hex2dec('44'));
        CMD_PREIGN = uint8(hex2dec('55'));
        CMD_WORK    = uint8(hex2dec('66'));
        CMD_TIMING  = uint8(hex2dec('77'));
        CMD_FAULT   = uint8(hex2dec('88'));
        CMD_SINGLE  = uint8(hex2dec('aa'));
        CMD_QSWITCH = uint8(hex2dec('bb'));
    end
    
    methods (Static)
        function bytes = encode(cmdCode, dataBytes)
            % encode 构造完整的数据帧
            % cmdCode: uint8 命令码
            % dataBytes: uint8数组, 长度不超过4
            arguments
                cmdCode (1,1) uint8
                dataBytes (1,:) uint8 = []
            end
            
            bytes = zeros(1, LaserProtocol.FRAME_LENGTH, 'uint8');
            bytes(1) = LaserProtocol.FRAME_HEAD;
            bytes(2) = cmdCode;
            
            len = min(length(dataBytes), 4);
            if len > 0
                bytes(3:2+len) = dataBytes(1:len);
            end
            
            bytes(7:10) = LaserProtocol.FRAME_TAIL;
        end
        
        function result = decode(rawBytes)
            % decode 解析数据帧
            % 返回 struct，失败则抛出异常或返回空
            rawBytes = uint8(rawBytes);
            if ~LaserProtocol.isValidFrame(rawBytes)
                error('LaserProtocol:InvalidFrame', '无效的数据帧');
            end
            
            result.cmd = rawBytes(2);
            result.data1 = rawBytes(3);
            result.data2 = rawBytes(4);
            result.data3 = rawBytes(5);
            result.data4 = rawBytes(6);
            result.raw = rawBytes;
        end
        
        function result = parseResponse(rawBytes)
            % 将解析后的字节映射为结构化的响应类型及其参数
            res = LaserProtocol.decode(rawBytes);
            result.type = 'unknown';
            result.params = struct();
            
            switch res.cmd
                case LaserProtocol.CMD_CONNECT
                    if res.data2 == hex2dec('11')
                        result.type = 'disconnect_ack';
                    else
                        result.type = 'connect_ack';
                        result.params.voltage = LaserProtocol.bytesToVoltage(res.data1, res.data2);
                        result.params.freq = res.data4;
                    end
                case LaserProtocol.CMD_VOLTAGE
                    result.type = 'voltage_ack';
                    result.params.voltage = LaserProtocol.bytesToVoltage(res.data1, res.data2);
                case LaserProtocol.CMD_DIVIDER
                    result.type = 'divider_ack';
                    result.params.divider = res.data2;
                case LaserProtocol.CMD_FREQ
                    result.type = 'freq_ack';
                    result.params.freq = res.data2;
                case LaserProtocol.CMD_PREIGN
                    if res.data2 == hex2dec('55')
                        result.type = 'preign_on_ack';
                    elseif res.data2 == 0
                        result.type = 'preign_off_ack';
                    end
                case LaserProtocol.CMD_WORK
                    if res.data2 == hex2dec('66')
                        result.type = 'work_on_ack';
                    elseif res.data2 == 0
                        result.type = 'work_off_ack';
                    elseif res.data2 == hex2dec('11')
                        result.type = 'single_shot_exec_ack';
                    end
                case LaserProtocol.CMD_TIMING
                    if res.data2 == hex2dec('77')
                        result.type = 'timing_ext_ack';
                    elseif res.data2 == 0
                        result.type = 'timing_int_ack';
                    elseif res.data2 == 1
                        result.type = 'timing_ext_q_ack';
                    elseif res.data2 == 2
                        result.type = 'timing_ext_noq_ack';
                    end
                case LaserProtocol.CMD_SINGLE
                    if res.data2 == hex2dec('aa')
                        result.type = 'single_on_ack';
                    elseif res.data2 == 0
                        result.type = 'single_off_ack';
                    end
                case LaserProtocol.CMD_QSWITCH
                    if res.data2 == hex2dec('bb')
                        result.type = 'qswitch_on_ack';
                    elseif res.data2 == 0
                        result.type = 'qswitch_off_ack';
                    end
                case LaserProtocol.CMD_FAULT
                    result.type = 'fault';
                    if res.data2 == 1
                        result.params.faultType = 'water';
                    elseif res.data2 == 2
                        result.params.faultType = 'door';
                    end
            end
        end
        
        function [VIH, VIL] = voltageToBytes(ratio)
            % voltageToBytes 电压比 1-1000 转双字节
            arguments
                ratio (1,1) double
            end
            ratio = max(1, min(1000, round(ratio)));
            VIH = uint8(bitshift(uint16(ratio), -8));
            VIL = uint8(bitand(uint16(ratio), 255));
        end
        
        function ratio = bytesToVoltage(VIH, VIL)
            % bytesToVoltage 双字节转电压比
            ratio = double(bitshift(uint16(VIH), 8) + uint16(VIL));
        end
        
        function valid = isValidFrame(bytes)
            % isValidFrame 检查帧合法性
            valid = false;
            if length(bytes) == LaserProtocol.FRAME_LENGTH
                if bytes(1) == LaserProtocol.FRAME_HEAD
                    if isequal(bytes(7:10), LaserProtocol.FRAME_TAIL)
                        valid = true;
                    end
                end
            end
        end
        
        function name = commandName(cmdCode)
            % commandName 返回命令人类可读名称
            switch uint8(cmdCode)
                case LaserProtocol.CMD_CONNECT
                    name = '联机';
                case LaserProtocol.CMD_VOLTAGE
                    name = '电压';
                case LaserProtocol.CMD_DIVIDER
                    name = '分频';
                case LaserProtocol.CMD_FREQ
                    name = '频率';
                case LaserProtocol.CMD_PREIGN
                    name = '预燃';
                case LaserProtocol.CMD_WORK
                    name = '工作';
                case LaserProtocol.CMD_TIMING
                    name = '时统';
                case LaserProtocol.CMD_FAULT
                    name = '故障';
                case LaserProtocol.CMD_SINGLE
                    name = '单次';
                case LaserProtocol.CMD_QSWITCH
                    name = '调Q';
                otherwise
                    name = '未知';
            end
        end
    end
end