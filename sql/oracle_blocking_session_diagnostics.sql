-- Oracle 11g/12c production-support diagnostic: identify active blocking sessions.
-- Read-only query. Requires appropriate access to V$SESSION and DBA_OBJECTS.
-- Run during the incident and capture results before any session-level action.
--
-- This query reports waiters whose BLOCKING_SESSION is currently identified by
-- Oracle. It does not kill sessions or prove that the blocker is safe to terminate.

SELECT
    waiter.sid                         AS waiting_sid,
    waiter.serial#                     AS waiting_serial,
    waiter.username                    AS waiting_user,
    waiter.machine                     AS waiting_machine,
    waiter.program                     AS waiting_program,
    waiter.sql_id                      AS waiting_sql_id,
    waiter.event                       AS wait_event,
    waiter.wait_class                  AS wait_class,
    waiter.seconds_in_wait             AS seconds_waiting,
    waiter.blocking_session_status     AS blocking_status,
    blocker.sid                        AS blocking_sid,
    blocker.serial#                    AS blocking_serial,
    blocker.username                   AS blocking_user,
    blocker.status                     AS blocking_session_state,
    blocker.machine                    AS blocking_machine,
    blocker.program                    AS blocking_program,
    blocker.sql_id                     AS blocking_sql_id,
    obj.owner                          AS waited_object_owner,
    obj.object_name                    AS waited_object_name,
    obj.object_type                    AS waited_object_type
FROM v$session waiter
LEFT JOIN v$session blocker
       ON blocker.sid = waiter.blocking_session
      AND blocker.inst_id = waiter.blocking_instance
LEFT JOIN dba_objects obj
       ON obj.object_id = waiter.row_wait_obj#
WHERE waiter.blocking_session_status = 'VALID'
  AND waiter.wait_class <> 'Idle'
ORDER BY waiter.seconds_in_wait DESC;

-- Quick follow-up: inspect the SQL text for a reported SQL_ID (substitute it).
-- Requires access to V$SQL; child cursors may contain different plans.
--
-- SELECT sql_id, child_number, plan_hash_value, executions,
--        elapsed_time, buffer_gets, rows_processed,
--        SUBSTR(sql_text, 1, 1000) AS sql_text
-- FROM v$sql
-- WHERE sql_id = 'REPLACE_WITH_SQL_ID'
-- ORDER BY child_number;
--
-- Incident handling:
-- 1. Identify the root blocker and determine whether it is part of a valid batch.
-- 2. Check transaction age and business impact with the application owner.
-- 3. Review application/job logs and recent deployments before taking action.
-- 4. Do not issue COMMIT, ROLLBACK, or ALTER SYSTEM KILL SESSION without approval.
-- 5. Recheck the wait chain after the owning transaction completes.
--
-- Notes:
-- * This uses V$SESSION (single-instance view). For RAC-wide triage, adapt to
--   GV$SESSION and join on INST_ID as well as SID.
-- * ROW_WAIT_OBJ# may be -1 when Oracle cannot identify a specific row/object.
-- * A blocking session can be inactive while still holding an open transaction.
