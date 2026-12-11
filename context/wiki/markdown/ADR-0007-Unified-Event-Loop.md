# ADR-0007: Unified Event Loop and Cooperative Execution

[Русский](ADR-0007-Unified-Event-Loop-RU)

## Status

Draft engineering decision. This document does not describe an implemented server.

## Context

The existing dispatcher uses a ready queue and Chez Scheme continuations for cooperative execution. I/O processing and computational tasks need to share one event loop.

## Decision

The event loop acts as the dispatcher, replacing the separate `run-dispatcher` loop. There is one ready queue.

On each iteration:

1. If a task is ready, run one task until it finishes or calls `async-yield`. A finished task leaves the queue; a yielded continuation goes to its tail.
2. Poll for I/O readiness. Block if the ready queue is now empty; otherwise poll without blocking.
3. Handle readiness for accept, read, or write operations, enqueue new tasks as needed, and repeat.

The execution quantum is determined by task logic, not elapsed time.

### Streaming request processing

Read up to 1024 bytes per operation. Turn incoming chunks into parsing tasks. The incremental parser preserves state across chunks and produces database tasks as it recognizes semantically complete constructs. Read chunks, syntax boundaries, and task boundaries are independent.

Database tasks enter the ready queue and execute cooperatively. Their results are sent back through the socket. Socket I/O does not require continuations; their primary purpose is cooperative computation.

### Platforms

Use kqueue on macOS and epoll on Linux. Dispatcher logic is independent of the readiness backend.

### Current macOS prototype

- Registration: pass a structure containing the `fd` and `EVFILT_READ` to `kevent`. Register the listening socket at startup and each client socket after `accept`.
- Waiting: a separate `kevent` call waits on the whole `kqueue` and writes one event into a separate output buffer. Dispatch by `ident`: listening `fd` → `accept`, client `fd` → `read`.
- The received command becomes a queued task. In the tested path, the task executes `PUT`, sends a test `pong`, and closes the connection. Waiting is still blocking; partial reads and write readiness are not implemented yet.

### Graph workload for the prototype

A radix prefix scan finds the matching subtree even when the prefix ends inside a compressed segment. DFS visits the matched node and its descendants without visiting the subtree root's siblings. Scanning the `OUT` tag yields one edge value at a time; the test task counts them and periodically calls `async-yield`.

## Consequences and Limitations

- One event loop and one ready queue interleave I/O and database work.
- Execution may start before the entire request arrives if its semantics allow it.
- There is no forced preemption. A long-running task that does not yield can delay I/O.

## Open Questions

- Query language, presumably binary.
- Partial execution semantics.
- Connection context and parser state.
- Processing order of chunks from the same connection.
- Response buffering and partial writes.
- Backpressure.

These questions do not block implementation of the basic event loop.
