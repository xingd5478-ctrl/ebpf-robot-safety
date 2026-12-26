# eBPF 运行时监控 benchmark（2026-12-27）

## 环境与执行方式
- 宿主：Ubuntu Linux 6.17.0-23-generic（clang 18.1.3、go 1.22.2、libbpf/cilium-ebpf v0.17.3、BPF BTF 开启）；
- 项目：`/home/xingdong/ebpf-robot-safety/设计/软件`（eBPF 探针 + Go collector，API `:8090`）；
  编译：`make build-bpf`（loop/serial/sched 三个 `.bpf.o` 编译通过）、`make build-go`（`bin/collector` 构建通过）；
- collector 需要 root/CAP_BPF（`unprivileged_bpf_disabled=2`），以 `sudo env BPF_DIR=bpf ./bin/collector` 启动；
  已确认日志：`loop_monitor active`、`serial_monitor active`、`sched_monitor active`；
- 工作负载：`ros2/demo_control.py`（模拟 100 Hz 机器人控制环），通过 `/api/monitor_pid` 注册目标 PID 后采集；
- 指标过滤：`/api/loop` 返回的事件按 `PID == demo_control PID` 过滤；阈值来自 BPF 配置：
  warning 500 µs、critical 2000 µs；每个 scenario 前重启 collector 清零计数；
- 说明：Jetson Nano（Ubuntu 18.04 / kernel 4.9）不支持 ringbuf 等新 BPF 特性，故 eBPF 运行时
  benchmark 在 PC（Ubuntu 6.17）用模拟 100 Hz 控制环完成；实验脚本 `scripts/bench_scenario.py`、
  结果 `求职规划/ebpf_{baseline,fault,contention,isolated}.json`、图 `求职规划/ebpf_benchmark.png`。

## 场景与结果（每个场景 20–22 s，目标 PID 事件）

| 场景 | 事件数 | warning / critical | P50 (µs) | P95 (µs) | max (µs) |
|---|---|---|---|---|---|
| baseline（100 Hz 无故障） | 8 | 8 / 0 | 662 | 1002 | 1002 |
| fault（每 5 s 注入 3–8 ms 延迟） | 7 | 2 / 5 | 2565 | 7319 | 7319 |
| contention（demo 与 2 个 busy loop 同绑 CPU0） | 14 | 13 / 1 | 790 | 1999 | 2322 |
| isolated（busy loop 在 CPU0，demo 绑 CPU1） | 0 | 0 / 0 | <500（未触发） | <500 | <500 |

## 结论
1. **故障注入可被检测**：fault 场景产生 5 次 critical 事件（与 ~4–5 次注入吻合），max jitter 7.3 ms；
   baseline 无 critical、max ~1 ms，说明事件与注入延迟对应。
2. **CPU 竞争可被观测**：同核竞争让 demo 的 warning 事件从 8 增至 14（P95 1.0→2.0 ms，max 2.3 ms），
   并出现 critical；把 demo 绑到空闲核（isolated）后目标 PID 全部低于 500 µs 检测阈值（0 事件），
   验证了“CPU 绑核隔离”这一实时性优化建议的有效性。
3. **工程限制（如实记录）**：collector 默认对非注册 PID 做 1/64 采样，系统其他进程仍会产生事件
   （需按 PID 过滤）；serial_monitor 对随机 tty 会报 serial stall，不能直接作为机器人串口告警；
   Jetson kernel 4.9 无法加载当前 ringbuf 版本，若要在机器人上运行需改写为 perf_event_array + 旧内核兼容版本；
   demo 的 100 Hz 是 Python `time.sleep` 模拟，不代表 STM32 真实控制环。

## 简历可写条目
- 基于 eBPF + Go 的机器人控制环运行时监控：编译/加载 loop/serial/sched 三类探针，验证 100 Hz 模拟控制环
  在故障注入与 CPU 竞争下的抖动（fault max 7.3 ms、critical 5 次；同核竞争 P95 2.0 ms；绑核隔离后 0 事件），
  并给出 CPU 绑核实时性优化建议（GitHub: ebpf-robot-safety）。
