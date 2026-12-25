### Changed

- **dist/job: `job_await` hands a task's result over, and the node keeps nothing of the task** (AGORA-1733, breaking). It copied the result and kept it, so a node grew with every job it had ever submitted, and each `job_has`, `job_await` and arriving result walked them all. A second `job_await` of the same task answers None. *Migration:* a program that reads a result more than once keeps what the first `job_await` gives it; one that will not read a result calls the new `job_forget` with the task's id. A result the node did not ask for is dropped.

### Performance

- **A connection wakes one of the fibers that wait to accept on its listener** (AGORA-1733). It woke them all, and all but one found nothing. The woken fiber wakes the next one when another connection waits already. With 8 fibers and connections that come one after another, the accepts that find nothing go from eight a connection to one. The unikernel's socket layer does the same.
- **ext/mcp_tasks finds a task in one step** (AGORA-1733). It compared the id with that of every task it held, up to 2048, and looked at each one's TTL as well. It looks in the bucket a keyed hash of the id names, compares the one or two ids there in constant time as before, and walks the tasks for their TTLs only when one has run out.
