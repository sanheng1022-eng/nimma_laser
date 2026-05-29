% main.m - Nimma 激光器上位机主启动入口
clear all; close all; clc;

% 创建并启动 GUI
gui = LaserControlGUI();
disp('GUI启动成功。请选择模式（模拟器/真机）进行联机。');