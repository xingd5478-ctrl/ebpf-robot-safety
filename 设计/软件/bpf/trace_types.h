// Minimal BTF type definitions for tracepoints used by sched_monitor.
// These mirror the kernel's trace_event_raw types; field reads use CO-RE
// (BPF_CORE_READ) so offsets are relocated against the target kernel BTF.

#ifndef __TRACE_TYPES_H__
#define __TRACE_TYPES_H__

struct trace_entry {
    unsigned short type;
    unsigned char flags;
    unsigned char preempt_count;
    int pid;
} __attribute__((preserve_access_index));

struct trace_event_raw_sched_wakeup_template {
    struct trace_entry ent;
    char comm[16];
    int pid;
    int prio;
    int target_cpu;
    char __data[0];
} __attribute__((preserve_access_index));

struct trace_event_raw_sched_switch {
    struct trace_entry ent;
    char prev_comm[16];
    int prev_pid;
    int prev_prio;
    long int prev_state;
    char next_comm[16];
    int next_pid;
    int next_prio;
    char __data[0];
} __attribute__((preserve_access_index));

#endif
