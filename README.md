<p align="center">
  <img src="https://img.shields.io/badge/eBPF-Linux_Kernel-FF9900?style=flat&logo=linux&logoColor=white" alt="eBPF">
  <img src="https://img.shields.io/badge/Go-1.22+-00ADD8?style=flat&logo=go&logoColor=white" alt="Go">
  <img src="https://img.shields.io/badge/Python-3.9+-3776AB?style=flat&logo=python&logoColor=white" alt="Python">
  <img src="https://img.shields.io/badge/STM32-F103-blue?style=flat&logo=stmicroelectronics" alt="STM32">
</p>

<h1 align="center">基于 eBPF 的机器人实时控制<br>安全监控系统</h1>

<p align="center"><strong>在 Linux 内核里埋三个探针，无侵入地守护机器人的每一次控制循环</strong><br>
邢栋 · 天津中德应用技术大学 机械工程学院 · 2026</p>

---

## 项目概述

机器人控制系统的**实时性失效**是导致安全事故的主要根源——控制周期抖动、串口通信中断、CPU 调度延迟三者构成了"实时性三角"。传统方案（硬件 Watchdog、应用层心跳）要么粒度太粗，要么具有侵入性。

本项目利用 **eBPF（Extended Berkeley Packet Filter）** 技术，在 Linux 内核中部署三个轻量级探针，实现对机器人控制循环的**非侵入式、微秒级、全覆盖**安全监控。

---

## 核心创新

<table>
<tr>
<td width="50%">

### 三个内核探针

| 探针 | Hook 点 | 监控对象 | 告警阈值 |
|:---|:---|:---|:---|
| `loop_monitor` | `tracepoint/sys_enter_nanosleep`<br>`tracepoint/sys_enter_clock_nanosleep` | 控制线程休眠间隔 | >500μs WARNING<br>>2ms CRITICAL |
| `serial_monitor` | `kprobe/tty_write`<br>`kprobe/tty_read` | 串口通信延迟 | 读间隔>100ms 停顿 |
| `sched_monitor` | `tracepoint/sched_wakeup`<br>`tracepoint/sched_switch` | Linux 调度等待 | >10ms WARNING |

</td>
<td width="50%">

### 关键指标

- **检测延迟** < 100ms（eBPF vs Watchdog 200ms+）
- **CPU 开销**：见 benchmark 记录（历史实验 <0.02%，当前版本需复测）
- **非侵入** — 零行应用代码修改
- **部署** — 单二进制 `collector`，无外部依赖
- **架构** — Go 采集器 + REST API + Web Dashboard

</td>
</tr>
</table>

---

## 系统架构

```
┌──────────────────────────────────────────────────────────────┐
│                    Linux 单板（树莓派 / Jetson / NUC）         │
│                                                              │
│   ┌───────────── Kernel Space ─────────────┐                 │
│   │                                         │                 │
│   │  ┌──────────┐ ┌──────────┐ ┌──────────┐│                 │
│   │  │loop_monitor│ │serial_mon│ │sched_mon ││  ← eBPF 探针  │
│   │  │ nanosleep│ │ tty_r/w  │ │sched_sw  ││                 │
│   │  └─────┬─────┘ └────┬─────┘ └────┬─────┘│                 │
│   │        │             │            │      │                 │
│   │        └─────────┬───┴────────────┘      │                 │
│   │                  │ Ring Buffer            │                 │
│   └──────────────────┼───────────────────────┘                 │
│                      │                                         │
│   ┌────────────────── User Space ─────────────┐                │
│   │                                           │                │
│   │   Go Collector (libbpf + REST :8090)       │                │
│   │        │          │          │             │                │
│   │   ┌────┴───┐ ┌───┴───┐ ┌───┴──────┐      │                │
│   │   │Web 仪表盘│ │REST API│ │告警推送  │      │                │
│   │   └────────┘ └───────┘ └──────────┘      │                │
│   └───────────────────────────────────────────┘                │
│                                                                 │
├─────────────────────────────────────────────────────────────────┤
│                    STM32F103（嵌入式 MCU）                        │
│   ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌──────────┐      │
│   │ FreeRTOS  │  │ MPU6050  │  │ PID 控制  │  │ IWDG     │      │
│   │ 4 任务    │  │ 100Hz    │  │ Madgwick  │  │ 硬件看门狗│      │
│   └──────────┘  └──────────┘  └──────────┘  └──────────┘      │
└──────────────────────────────────────────────────────────────────┘
```

---

## 探针详解

### 1. loop_monitor — 控制线程休眠间隔

Hook 到 `sys_enter_nanosleep` / `sys_enter_clock_nanosleep`，测量进程两次进入休眠系统调用之间的间隔；它不等同于直接测量 hrtimer 的真实唤醒延迟。

> 控制周期不稳 → PID 输出不准 → 机器人抖动/失稳

### 2. serial_monitor — 串口通信安全

Hook 到 `tty_write` / `tty_read`，监控 Linux SBC ↔ STM32 的 UART 通信健康度。

> 串口断连 → 传感器数据停滞 → 控制环开环 → 失控

### 3. sched_monitor — 线程调度等待

Hook 到 `sched_wakeup` + `sched_switch` tracepoint，按 PID 过滤，测量被唤醒后等待 CPU 的时间；不绑定 ROS2。

> CPU 被抢占 → 控制线程得不到执行 → 实时性破坏

---

## 快速开始（5 分钟）

```bash
# 1. 编译探针 + 采集器
cd 设计/软件
make build-bpf
make build-go

# 2. 先缓存 sudo 凭据（脚本不再保存密码），再启动安全监控器（需要 root 权限加载 eBPF）
sudo -v
sudo BPF_DIR=bpf ./bin/collector
# 输出: [collector] Robot Safety Monitor running — API on :8090

# 3. 启动模拟机器人（含故障注入）
python3 ros2/demo_control.py --fault 5

# 4. 打开仪表盘
# 浏览器访问 http://localhost:8090
```

Linux 一键构建 + 启动 + 测试 + 证据收集：

```bash
cd 设计/软件
bash scripts/verify_linux.sh
```

---

## 实验验证

| 实验 | 内容 | 关键发现 |
|:---|:---|:---|
| 故障注入 | 控制线程休眠/串口/调度故障 | 历史实验记录；检测延迟需按当前版本复测 |
| ESTOP 延迟 | 50 次 API 命令通路测试 | API 命令队列延迟；**不是物理急停** |
| eBPF vs Watchdog | 对比实验 | eBPF 检测粒度 μs 级，Watchdog ms 级 |
| CPU 开销 | perf 性能测试 | 历史记录 <0.02%（需复测） |
| 当前验证范围 | 软件原型 / 模拟故障注入 | 电机未连接；未完成物理急停闭环 |

### 2026-12-27 Benchmark（Ubuntu 6.17 / PC）

> 100 Hz 模拟控制环，**PC 上**完成；Jetson 4.9 不支持 ringbuf，未在机器人上部署。

| 场景 | 事件数 | warning / critical | P50 | P95 | max |
|---|---:|---:|---:|---:|---:|
| baseline | 8 | 8 / 0 | 662 µs | 1.0 ms | 1.0 ms |
| fault（3–8 ms 延迟） | 7 | 2 / 5 | 2.6 ms | **7.3 ms** | **7.3 ms** |
| contention（同核竞争） | 14 | 13 / 1 | 790 µs | 2.0 ms | 2.3 ms |
| isolated（CPU 绑核隔离） | 0 | 0 / 0 | <500 µs | <500 µs | <500 µs |

完整报告：[`设计/软件/docs/benchmark_2026-12-27.md`](设计/软件/docs/benchmark_2026-12-27.md)。

![eBPF benchmark](设计/软件/docs/ebpf_benchmark.png)

---

## 安全说明

- 当前脚本不再保存 sudo 密码；实验脚本使用 `sudo -n`，运行前先执行 `sudo -v` 缓存凭据。
- 如果旧提交中存在明文密码，请立即更换密码并用 `git filter-repo` / BFG 清理 Git 历史；仅删除当前文件不够。

## API 接口

| 端点 | 说明 |
|:---|:---|
| `GET /api/summary` | 全局安全状态（NOMINAL / WARNING / CRITICAL） |
| `GET /api/loop` | 控制线程休眠间隔事件历史 |
| `GET /api/serial` | 串口通信事件历史 |
| `GET /api/sched` | 调度延迟事件历史 |
| `GET /api/alerts` | 安全告警列表 |
| `GET /` | 实时安全仪表盘 |

---

## 技术栈

| 层 | 技术 |
|:---|:---|
| 内核探针 | C (eBPF) + libbpf + clang/LLVM；sched tracepoint 已用 CO-RE（单内核 6.6 验证，双内核待做） |
| 数据采集 | Go + cilium/ebpf + net/http |
| 前端 | HTML5 + Chart.js（实时波形） |
| 控制程序 | Python 3 串口程序；ROS2 封装为后续计划 |
| 嵌入式 | C + FreeRTOS + STM32 HAL + IWDG |

---

<p align="center"><sub>本项目为大疆创新实习申请作品附件 · DJI Internship Portfolio</sub></p>
