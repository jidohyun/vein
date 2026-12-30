------------------------------ MODULE Vein ------------------------------
EXTENDS Naturals

CONSTANTS Lanes, MaxQueue

VARIABLES
    daemonState,
    leadActiveTurn,
    leadQueue,
    laneState,
    laneActiveTurn,
    laneQueue,
    lanePerm,
    laneExec,
    laneVerified,
    laneCloseAuth

vars == <<
    daemonState,
    leadActiveTurn,
    leadQueue,
    laneState,
    laneActiveTurn,
    laneQueue,
    lanePerm,
    laneExec,
    laneVerified,
    laneCloseAuth
>>

DaemonStates == {"Running", "Crashed"}
LaneStates == {"Unlaunched", "Active", "Paused", "HumanTakeover", "DoneClaimed", "Closed"}
PermStates == {"None", "Pending", "Approved", "Denied"}
CloseAuthStates == {"None", "Approved", "Timeout"}

TypeOK ==
    /\ daemonState \in DaemonStates
    /\ leadActiveTurn \in 0..1
    /\ leadQueue \in 0..MaxQueue
    /\ laneState \in [Lanes -> LaneStates]
    /\ laneActiveTurn \in [Lanes -> 0..1]
    /\ laneQueue \in [Lanes -> 0..MaxQueue]
    /\ lanePerm \in [Lanes -> PermStates]
    /\ laneExec \in [Lanes -> BOOLEAN]
    /\ laneVerified \in [Lanes -> BOOLEAN]
    /\ laneCloseAuth \in [Lanes -> CloseAuthStates]

Init ==
    /\ daemonState = "Running"
    /\ leadActiveTurn = 0
    /\ leadQueue = 0
    /\ laneState = [l \in Lanes |-> "Unlaunched"]
    /\ laneActiveTurn = [l \in Lanes |-> 0]
    /\ laneQueue = [l \in Lanes |-> 0]
    /\ lanePerm = [l \in Lanes |-> "None"]
    /\ laneExec = [l \in Lanes |-> FALSE]
    /\ laneVerified = [l \in Lanes |-> FALSE]
    /\ laneCloseAuth = [l \in Lanes |-> "None"]

\* ============================================================================
\* Lead Session Actions
\* ============================================================================

LeadEnqueue ==
    /\ daemonState = "Running"
    /\ leadQueue < MaxQueue
    /\ leadQueue' = leadQueue + 1
    /\ UNCHANGED <<daemonState, leadActiveTurn, laneState, laneActiveTurn, laneQueue, lanePerm, laneExec, laneVerified, laneCloseAuth>>

LeadStartTurn ==
    /\ daemonState = "Running"
    /\ leadActiveTurn = 0
    /\ leadQueue > 0
    /\ leadActiveTurn' = 1
    /\ leadQueue' = leadQueue - 1
    /\ UNCHANGED <<daemonState, laneState, laneActiveTurn, laneQueue, lanePerm, laneExec, laneVerified, laneCloseAuth>>

LeadFinishTurn ==
    /\ daemonState = "Running"
    /\ leadActiveTurn = 1
    /\ leadActiveTurn' = 0
    /\ UNCHANGED <<daemonState, leadQueue, laneState, laneActiveTurn, laneQueue, lanePerm, laneExec, laneVerified, laneCloseAuth>>

\* ============================================================================
\* Worker Lane Lifecycle and Turn Serialization Actions
\* ============================================================================

LaunchLane(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "Unlaunched"
    /\ laneState' = [laneState EXCEPT ![l] = "Active"]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneActiveTurn, laneQueue, lanePerm, laneExec, laneVerified, laneCloseAuth>>

EnqueueLaneMsg(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] \in {"Active", "Paused", "HumanTakeover", "DoneClaimed"}
    /\ laneQueue[l] < MaxQueue
    /\ laneQueue' = [laneQueue EXCEPT ![l] = laneQueue[l] + 1]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneState, laneActiveTurn, lanePerm, laneExec, laneVerified, laneCloseAuth>>

StartLaneTurn(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "Active"
    /\ laneActiveTurn[l] = 0
    /\ laneQueue[l] > 0
    /\ lanePerm[l] = "None"
    /\ laneExec[l] = FALSE
    /\ laneActiveTurn' = [laneActiveTurn EXCEPT ![l] = 1]
    /\ laneQueue' = [laneQueue EXCEPT ![l] = laneQueue[l] - 1]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneState, lanePerm, laneExec, laneVerified, laneCloseAuth>>

FinishLaneTurn(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "Active"
    /\ laneActiveTurn[l] = 1
    /\ lanePerm[l] # "Pending"
    /\ laneExec[l] = FALSE
    /\ laneActiveTurn' = [laneActiveTurn EXCEPT ![l] = 0]
    /\ lanePerm' = [lanePerm EXCEPT ![l] = "None"]
    /\ laneExec' = [laneExec EXCEPT ![l] = FALSE]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneState, laneQueue, laneVerified, laneCloseAuth>>

\* ============================================================================
\* Permission Gate Actions
\* ============================================================================

RequestPermission(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "Active"
    /\ laneActiveTurn[l] = 1
    /\ lanePerm[l] \in {"None", "Denied"}
    /\ laneExec[l] = FALSE
    /\ lanePerm' = [lanePerm EXCEPT ![l] = "Pending"]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneState, laneActiveTurn, laneQueue, laneExec, laneVerified, laneCloseAuth>>

ApprovePermission(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "Active"
    /\ laneActiveTurn[l] = 1
    /\ lanePerm[l] = "Pending"
    /\ lanePerm' = [lanePerm EXCEPT ![l] = "Approved"]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneState, laneActiveTurn, laneQueue, laneExec, laneVerified, laneCloseAuth>>

DenyPermission(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "Active"
    /\ laneActiveTurn[l] = 1
    /\ lanePerm[l] = "Pending"
    /\ lanePerm' = [lanePerm EXCEPT ![l] = "Denied"]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneState, laneActiveTurn, laneQueue, laneExec, laneVerified, laneCloseAuth>>

ExecApprovedTool(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "Active"
    /\ laneActiveTurn[l] = 1
    /\ lanePerm[l] = "Approved"
    /\ laneExec[l] = FALSE
    /\ laneExec' = [laneExec EXCEPT ![l] = TRUE]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneState, laneActiveTurn, laneQueue, lanePerm, laneVerified, laneCloseAuth>>

FinishApprovedTool(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "Active"
    /\ laneActiveTurn[l] = 1
    /\ lanePerm[l] = "Approved"
    /\ laneExec[l] = TRUE
    /\ laneExec' = [laneExec EXCEPT ![l] = FALSE]
    /\ lanePerm' = [lanePerm EXCEPT ![l] = "None"]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneState, laneActiveTurn, laneQueue, laneVerified, laneCloseAuth>>

\* ============================================================================
\* Pause and Human Takeover Actions
\* ============================================================================

PauseLane(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "Active"
    /\ laneState' = [laneState EXCEPT ![l] = "Paused"]
    /\ laneActiveTurn' = [laneActiveTurn EXCEPT ![l] = 0]
    /\ lanePerm' = [lanePerm EXCEPT ![l] = "None"]
    /\ laneExec' = [laneExec EXCEPT ![l] = FALSE]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneQueue, laneVerified, laneCloseAuth>>

ResumeLane(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "Paused"
    /\ laneState' = [laneState EXCEPT ![l] = "Active"]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneActiveTurn, laneQueue, lanePerm, laneExec, laneVerified, laneCloseAuth>>

HumanTakeover(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] \in {"Active", "Paused"}
    /\ laneState' = [laneState EXCEPT ![l] = "HumanTakeover"]
    /\ laneActiveTurn' = [laneActiveTurn EXCEPT ![l] = 0]
    /\ lanePerm' = [lanePerm EXCEPT ![l] = "None"]
    /\ laneExec' = [laneExec EXCEPT ![l] = FALSE]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneQueue, laneVerified, laneCloseAuth>>

HandBackToDaemon(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "HumanTakeover"
    /\ laneState' = [laneState EXCEPT ![l] = "Active"]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneActiveTurn, laneQueue, lanePerm, laneExec, laneVerified, laneCloseAuth>>

\* ============================================================================
\* Done-Claim, Verification, Objection, and Verified Close Actions
\* ============================================================================

ClaimDone(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "Active"
    /\ laneActiveTurn[l] = 0
    /\ laneQueue[l] = 0
    /\ lanePerm[l] = "None"
    /\ laneExec[l] = FALSE
    /\ laneState' = [laneState EXCEPT ![l] = "DoneClaimed"]
    /\ laneVerified' = [laneVerified EXCEPT ![l] = FALSE]
    /\ laneCloseAuth' = [laneCloseAuth EXCEPT ![l] = "None"]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneActiveTurn, laneQueue, lanePerm, laneExec>>

VerifyDonePass(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "DoneClaimed"
    /\ laneVerified[l] = FALSE
    /\ laneVerified' = [laneVerified EXCEPT ![l] = TRUE]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneState, laneActiveTurn, laneQueue, lanePerm, laneExec, laneCloseAuth>>

VerifyDoneFail(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "DoneClaimed"
    /\ laneVerified[l] = FALSE
    /\ laneState' = [laneState EXCEPT ![l] = "Active"]
    /\ laneVerified' = [laneVerified EXCEPT ![l] = FALSE]
    /\ laneCloseAuth' = [laneCloseAuth EXCEPT ![l] = "None"]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneActiveTurn, laneQueue, lanePerm, laneExec>>

ObjectDone(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "DoneClaimed"
    /\ laneState' = [laneState EXCEPT ![l] = "Active"]
    /\ laneVerified' = [laneVerified EXCEPT ![l] = FALSE]
    /\ laneCloseAuth' = [laneCloseAuth EXCEPT ![l] = "None"]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneActiveTurn, laneQueue, lanePerm, laneExec>>

ApproveClose(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "DoneClaimed"
    /\ laneVerified[l] = TRUE
    /\ laneQueue[l] = 0
    /\ laneState' = [laneState EXCEPT ![l] = "Closed"]
    /\ laneCloseAuth' = [laneCloseAuth EXCEPT ![l] = "Approved"]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneActiveTurn, laneQueue, lanePerm, laneExec, laneVerified>>

ObjectionTimeoutClose(l) ==
    /\ daemonState = "Running"
    /\ laneState[l] = "DoneClaimed"
    /\ laneVerified[l] = TRUE
    /\ laneQueue[l] = 0
    /\ laneState' = [laneState EXCEPT ![l] = "Closed"]
    /\ laneCloseAuth' = [laneCloseAuth EXCEPT ![l] = "Timeout"]
    /\ UNCHANGED <<daemonState, leadActiveTurn, leadQueue, laneActiveTurn, laneQueue, lanePerm, laneExec, laneVerified>>

\* ============================================================================
\* Daemon Crash and Replay Recovery Actions
\* ============================================================================

DaemonCrash ==
    /\ daemonState = "Running"
    /\ daemonState' = "Crashed"
    /\ leadActiveTurn' = 0
    /\ laneActiveTurn' = [l \in Lanes |-> 0]
    /\ lanePerm' = [l \in Lanes |-> "None"]
    /\ laneExec' = [l \in Lanes |-> FALSE]
    /\ UNCHANGED <<leadQueue, laneState, laneQueue, laneVerified, laneCloseAuth>>

DaemonRecover ==
    /\ daemonState = "Crashed"
    /\ daemonState' = "Running"
    /\ UNCHANGED <<leadActiveTurn, leadQueue, laneState, laneActiveTurn, laneQueue, lanePerm, laneExec, laneVerified, laneCloseAuth>>

\* ============================================================================
\* Next-State Relation and Specification
\* ============================================================================

LaneAction(l) ==
    \/ LaunchLane(l)
    \/ EnqueueLaneMsg(l)
    \/ StartLaneTurn(l)
    \/ FinishLaneTurn(l)
    \/ RequestPermission(l)
    \/ ApprovePermission(l)
    \/ DenyPermission(l)
    \/ ExecApprovedTool(l)
    \/ FinishApprovedTool(l)
    \/ PauseLane(l)
    \/ ResumeLane(l)
    \/ HumanTakeover(l)
    \/ HandBackToDaemon(l)
    \/ ClaimDone(l)
    \/ VerifyDonePass(l)
    \/ VerifyDoneFail(l)
    \/ ObjectDone(l)
    \/ ApproveClose(l)
    \/ ObjectionTimeoutClose(l)

Next ==
    \/ LeadEnqueue
    \/ LeadStartTurn
    \/ LeadFinishTurn
    \/ DaemonCrash
    \/ DaemonRecover
    \/ \E l \in Lanes : LaneAction(l)

Spec == Init /\ [][Next]_vars

\* ============================================================================
\* Safety Invariants
\* ============================================================================

SingleActiveTurn ==
    /\ leadActiveTurn <= 1
    /\ (daemonState = "Crashed" => leadActiveTurn = 0)
    /\ \A l \in Lanes :
         /\ laneActiveTurn[l] <= 1
         /\ (laneState[l] \in {"Unlaunched", "Closed", "DoneClaimed"} => laneActiveTurn[l] = 0)
         /\ (daemonState = "Crashed" => laneActiveTurn[l] = 0)

NoSendWhenPausedOrTakenOver ==
    \A l \in Lanes :
        laneState[l] \in {"Paused", "HumanTakeover"} =>
            /\ laneActiveTurn[l] = 0
            /\ lanePerm[l] = "None"
            /\ laneExec[l] = FALSE

VerifiedCloseOnly ==
    \A l \in Lanes :
        /\ (laneState[l] = "Closed" =>
              /\ laneVerified[l] = TRUE
              /\ laneCloseAuth[l] \in {"Approved", "Timeout"}
              /\ laneQueue[l] = 0)
        /\ (laneState[l] # "Closed" => laneCloseAuth[l] = "None")
        /\ (laneState[l] \notin {"DoneClaimed", "Closed"} => laneVerified[l] = FALSE)

PermissionBeforeExec ==
    \A l \in Lanes :
        /\ (laneExec[l] = TRUE =>
              /\ lanePerm[l] = "Approved"
              /\ laneActiveTurn[l] = 1
              /\ laneState[l] = "Active"
              /\ daemonState = "Running")
        /\ (lanePerm[l] \in {"Pending", "Denied"} => laneExec[l] = FALSE)
        /\ (lanePerm[l] # "None" =>
              /\ laneActiveTurn[l] = 1
              /\ laneState[l] = "Active"
              /\ daemonState = "Running")

CrashRecoverable ==
    daemonState = "Crashed" =>
        /\ leadActiveTurn = 0
        /\ \A l \in Lanes :
             /\ laneActiveTurn[l] = 0
             /\ lanePerm[l] = "None"
             /\ laneExec[l] = FALSE

=============================================================================
