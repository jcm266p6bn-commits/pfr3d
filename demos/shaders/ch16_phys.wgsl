// ===========================================================================
// DEMO.Ch16Phys — Contact-Manifold Graph Coloring & 4-Phase Parallel Physics
// AUTO-GENERATED from Haskell 3-Tier EDSL (Pfr3d.GPU.BMF + Pfr3d.Physics.Parallel)
//
// Invariants verified statically by Pfr3d.Verify.ADD:
//   * ZERO atomic types / atomic* builtins across ALL 6 compute stages
//   * ZERO mat2x2..mat4x4 projection/view/model matrices
//   * Stage 4 (color_bipartite_mis): 1,024 B workgroup mem, bijective perm32,
//     64-bit mex fast path + unbounded >= 64 fallback (zero truncation)
//   * Stage 6 (substep_solver_4phase): ONLY 4 B workgroup mem (wgNumColors),
//     workgroupUniformLoad + standalone storageBarrier() outside stride loops
// ===========================================================================

const MAX_BODIES: u32    = 24u;
const MAX_PAIRS: u32     = 512u;
const MAX_CAND_MFS: u32  = 256u;
const MAX_MANIFOLDS: u32 = 128u;
const MAX_EDGES: u32     = 256u;
const MAX_COLOR_CAP: u32 = 64u;
const HIST_LEN: u32      = 192u;
const UNCOLORED: u32     = 0xFFFFFFFFu;
const SPEC_MARGIN: f32   = 0.045;
const SLIP_EPS: f32      = 1.0e-7;
const WORKGROUP_SIZE: u32 = 256u;

struct Motor {
    q0: vec4<f32>, // (s, e23, e31, e12)
    q1: vec4<f32>, // (e01, e02, e03, e0123)
};

struct Bivector {
    e: vec3<f32>,  // (e23, e31, e12)
    i: vec3<f32>,  // (e01, e02, e03)
};

struct FrameParams {
    viewport:  vec4<f32>, // (w, h, scenario 0..2, solverMode 0=PGS/1=Jac1/2=Jac0.25)
    solverCfg: vec4<f32>, // (nSub, compliance alpha, muS, muK)
    simParams: vec4<f32>, // (restE, gravG, frameDt, kinSpeed)
    camOrbit:  vec4<f32>, // (camYaw, camPitch, camDist, focal)
    flags0:    vec4<f32>, // (resetReq, isPaused, doStep, showColorGraph)
    flags1:    vec4<f32>, // (kinMode 0=osc/1=push/2=hold, kinPushTrig, colorBodies, jacOmega)
};

// 16-byte aligned SoA rigid-body buffer (5,104 B)
struct BodySoA {
    m:           array<Motor, 24>,
    mPrev:       array<Motor, 24>,
    bE:          array<vec4<f32>, 24>, // .xyz = omega, .w = 1
    bI:          array<vec4<f32>, 24>, // .xyz = vBody, .w = 0
    bPreE:       array<vec4<f32>, 24>, // Phase-1 saved omega_pre; .w = pre-cleanup Study err
    bPreI:       array<vec4<f32>, 24>, // Phase-1 saved vBody_pre
    half:        array<vec4<f32>, 24>, // .xyz = half extents, .w = mass
    iner:        array<vec4<f32>, 24>, // (m, J1, J2, J3)
    invIner:     array<vec4<f32>, 24>, // (1/m, 1/J1, 1/J2, 1/J3) — 0 for static/kinematic
    aabbMin:     array<vec4<f32>, 24>, // .xyz = min, .w = effMargin
    aabbMax:     array<vec4<f32>, 24>, // .xyz = max, .w = role (0=Stat,1=Dyn,2=Kin)
    camMotor:    Motor,
    camRev:      Motor,
    camPosFocal: vec4<f32>,
    metaU:       vec4<u32>,            // (numBodies, numDyn, floorBodyId, inited)
    kinState:    vec4<f32>,            // (kinPhase, kinPosX, topBodyIdx, idealTopY)
};

// Stage 1 output: speculative Broadphase pair flags & compacted pairs (6,160 B)
struct BroadBuf {
    header:      vec4<u32>,            // (numCandPairs, numRawPairs, 0, 0)
    pairFlags:   array<u32, 512>,
    pairKeysRaw: array<u32, 512>,
    candPairs:   array<u32, 512>,
};

struct ContactPtBuf {
    rA:   vec4<f32>, // .xyz = incident local anchor r_A, .w = lambda_n
    wPos: vec4<f32>, // .xyz = world contact point,       .w = gap g
    aux:  vec4<f32>, // .x = vnPre, .y = lambda_t, .z = isSticking, .w = minJRest(pt0)
};

struct ManifoldItem {
    infoU:  vec4<u32>,                 // (bodyA in B_dyn, bodyB, numPts 1..4, active)
    planeB: vec4<f32>,                 // reference plane Pi_B in body B local frame
    normW:  vec4<f32>,                 // .xyz = world normal B->A, .w = per-mf maxPen
    pts:    array<ContactPtBuf, 4>,
};

// Stage 2a output: uncompacted Narrowphase manifold candidates (62,480 B)
struct CandMfBuf {
    header:  vec4<u32>,                // (numSlots, 0, 0, 0)
    mfFlags: array<u32, 256>,
    candMfs: array<ManifoldItem, 256>,
};

// Stage 2b compacted manifolds + CSR-Gather Jacobi scratch (38,928 B)
struct ManifoldBuf {
    header:    vec4<u32>,              // (numManifolds, totalPts, 0, 0)
    manifolds: array<ManifoldItem, 128>,
    jacDeltaAE: array<vec4<f32>, 128>,
    jacDeltaAI: array<vec4<f32>, 128>,
    jacDeltaBE: array<vec4<f32>, 128>,
    jacDeltaBI: array<vec4<f32>, 128>,
};

// Stage 3 dynamic incidence CSR (@GPH.IncidenceCSR, 3,344 B)
struct CSRBuf {
    header:       vec4<u32>,           // (numEdges, 0, 0, 0)
    incStart:     array<u32, 32>,
    incEnd:       array<u32, 32>,
    csrManifolds: array<u32, 256>,
    keysA:        array<u32, 256>,
    keysB:        array<u32, 256>,
};

// Stage 4-5 color assignment & zero-truncation ManifoldColorBuckets (2,752 B)
struct ColorBucketsBuf {
    header0:          vec4<u32>,       // (numColors, numManifolds, misRounds, maxConflictDeg)
    header1:          vec4<u32>,       // (conflictCount, ptColorsEst, ptBarriersEst, zeroDropsOk)
    colorStart:       array<u32, 68>,
    colorEnd:         array<u32, 68>,
    orderedManifolds: array<u32, 128>,
    mfColor:          array<u32, 128>,
    bestPerBody:      array<u32, 32>,
    keysA:            array<u32, 128>,
    keysB:            array<u32, 128>,
};

// Stage 7 live GPU readback telemetry (first 64 B) + 192-frame history (6,224 B)
struct TelemetryBuf {
    metrics0: vec4<f32>,               // (maxPen, preCleanErr, simTime, topY)
    metrics1: vec4<f32>,               // (numManifolds, numColors, misRounds, maxConflictDeg)
    metrics2: vec4<f32>,               // (conflictCount, ptColorsEst, totalKE, jacobiDiv)
    metrics3: vec4<f32>,               // (minJRest, numManifolds, numContactPts, zeroDropsOk)
    histMeta: vec4<u32>,               // (head, count, 0, 0)
    histA:    array<vec4<f32>, 192>,   // (maxPen, logUnitErr, topY, totalKE)
    histB:    array<vec4<f32>, 192>,   // (numColors, numManifolds, ptColorsEst, idealTopY)
};

// ===========================================================================
// Layer-1 (RatAlg), Layer-2 (RealAlg) & Layer-3 (TransAlg) EDSL Kernels
// ===========================================================================
// Layer-1 RatAlg: PGA Motor reversion M~ (@PGA.StudyNorm)
fn motor_rev(a: Motor) -> Motor {
    return Motor(
        vec4<f32>(a.q0.x, (-a.q0.y), (-a.q0.z), (-a.q0.w)),
        vec4<f32>((-a.q1.x), (-a.q1.y), (-a.q1.z), a.q1.w)
    );
}

// Layer-1 RatAlg: 8-component even PGA Motor product (@PGA.StudyNorm)
fn motor_mul(a: Motor, b: Motor) -> Motor {
    return Motor(
        vec4<f32>(((((a.q0.x * b.q0.x) - (a.q0.w * b.q0.w)) - (a.q0.y * b.q0.y)) - (a.q0.z * b.q0.z)), ((((a.q0.w * b.q0.z) + (a.q0.x * b.q0.y)) + (a.q0.y * b.q0.x)) - (a.q0.z * b.q0.w)), ((((a.q0.x * b.q0.z) + (a.q0.y * b.q0.w)) + (a.q0.z * b.q0.x)) - (a.q0.w * b.q0.y)), ((((a.q0.w * b.q0.x) + (a.q0.x * b.q0.w)) + (a.q0.z * b.q0.y)) - (a.q0.y * b.q0.z))),
        vec4<f32>(((((((((a.q0.w * b.q1.y) + (a.q0.x * b.q1.x)) + (a.q1.x * b.q0.x)) + (a.q1.z * b.q0.z)) - (a.q0.y * b.q1.w)) - (a.q0.z * b.q1.z)) - (a.q1.w * b.q0.y)) - (a.q1.y * b.q0.w)), ((((((((a.q0.x * b.q1.y) + (a.q0.y * b.q1.z)) + (a.q1.x * b.q0.w)) + (a.q1.y * b.q0.x)) - (a.q0.w * b.q1.x)) - (a.q0.z * b.q1.w)) - (a.q1.w * b.q0.z)) - (a.q1.z * b.q0.y)), ((((((((a.q0.x * b.q1.z) + (a.q0.z * b.q1.x)) + (a.q1.y * b.q0.y)) + (a.q1.z * b.q0.x)) - (a.q0.w * b.q1.w)) - (a.q0.y * b.q1.y)) - (a.q1.w * b.q0.w)) - (a.q1.x * b.q0.z)), ((((((((a.q0.w * b.q1.z) + (a.q0.x * b.q1.w)) + (a.q0.y * b.q1.x)) + (a.q0.z * b.q1.y)) + (a.q1.w * b.q0.x)) + (a.q1.x * b.q0.y)) + (a.q1.y * b.q0.z)) + (a.q1.z * b.q0.w)))
    );
}

// Layer-1 RatAlg: Study norm M M~ = a + b I (@PGA.StudyNorm)
fn study_norm(a: Motor) -> vec2<f32> {
    return vec2<f32>(((((a.q0.w * a.q0.w) + (a.q0.x * a.q0.x)) + (a.q0.y * a.q0.y)) + (a.q0.z * a.q0.z)), (2.0 * ((((a.q0.x * a.q1.w) - (a.q0.w * a.q1.z)) - (a.q0.y * a.q1.x)) - (a.q0.z * a.q1.y))));
}

// Layer-1 RatAlg: Exact unit rational Cayley step U(dB) (@PGA.CayleyStep, @PHY.XPBDUpdate(2))
fn cayley_step(b: Bivector) -> Motor {
    let t0: f32 = (0.25 * b.e.x);
    let t1: f32 = (t0 * t0);
    let t2: f32 = (0.25 * b.e.y);
    let t3: f32 = (t2 * t2);
    let t4: f32 = (0.25 * b.e.z);
    let t5: f32 = (t4 * t4);
    let t6: f32 = (((1.0 - t1) - t3) - t5);
    let t7: f32 = (1.0 / (((1.0 + t1) + t3) + t5));
    let t8: f32 = (0.5 * b.e.x);
    let t9: f32 = (0.5 * b.e.y);
    let t10: f32 = (0.5 * b.e.z);
    let t11: f32 = (t0 * (0.25 * b.i.x));
    let t12: f32 = (t2 * (0.25 * b.i.y));
    let t13: f32 = (t4 * (0.25 * b.i.z));
    let t14: f32 = ((2.0 * ((t11 + t12) + t13)) * (t7 * t7));
    return Motor(
        vec4<f32>((t6 * t7), (-(t8 * t7)), (-(t9 * t7)), (-(t10 * t7))),
        vec4<f32>(((t8 * t14) - ((0.5 * b.i.x) * t7)), ((t9 * t14) - ((0.5 * b.i.y) * t7)), ((t10 * t14) - ((0.5 * b.i.z) * t7)), (((((2.0 * t11) + (2.0 * t12)) + (2.0 * t13)) * t7) + (t6 * t14)))
    );
}

// Layer-1 RatAlg: Pure translation Motor 1 - (1/2) e0 t (@GA.ParallelTrans)
fn make_translator(t: vec3<f32>) -> Motor {
    return Motor(
        vec4<f32>(1.0, 0.0, 0.0, 0.0),
        vec4<f32>((-(0.5 * t.x)), (-(0.5 * t.y)), (-(0.5 * t.z)), 0.0)
    );
}

// Layer-1 RatAlg: Unit Motor point sandwich M P(p) M~ (@PGA.MotorPreserv)
fn unit_motor_apply_point(a: Motor, p: vec3<f32>) -> vec3<f32> {
    let t0: f32 = (((a.q1.x + (a.q0.z * p.z)) - (a.q0.w * p.y)) - (a.q0.x * p.x));
    let t1: f32 = ((((a.q0.x * p.y) + (a.q0.y * p.z)) - a.q1.y) - (a.q0.w * p.x));
    let t2: f32 = ((((a.q0.w * p.z) + (a.q0.y * p.x)) + (a.q0.z * p.y)) - a.q1.w);
    let t3: f32 = (((a.q1.z + (a.q0.y * p.y)) - (a.q0.x * p.z)) - (a.q0.z * p.x));
    return vec3<f32>((-((((((((a.q0.w * a.q1.y) + (a.q0.x * a.q1.x)) + (a.q0.x * t0)) + (a.q0.y * a.q1.w)) - (a.q0.w * t1)) - (a.q0.y * t2)) - (a.q0.z * a.q1.z)) - (a.q0.z * t3))), ((((((((a.q0.w * a.q1.x) + (a.q0.w * t0)) + (a.q0.x * t1)) + (a.q0.z * t2)) - (a.q0.x * a.q1.y)) - (a.q0.y * a.q1.z)) - (a.q0.y * t3)) - (a.q0.z * a.q1.w)), (-((((((((a.q0.w * a.q1.w) + (a.q0.x * a.q1.z)) + (a.q0.x * t3)) + (a.q0.y * t1)) + (a.q0.z * a.q1.x)) + (a.q0.z * t0)) - (a.q0.w * t2)) - (a.q0.y * a.q1.y))));
}

// Layer-1 RatAlg: Unit Motor direction sandwich M D(v) M~ (@PGA.MotorPreserv)
fn unit_motor_apply_dir(a: Motor, v: vec3<f32>) -> vec3<f32> {
    let t0: f32 = (((a.q0.z * v.z) - (a.q0.w * v.y)) - (a.q0.x * v.x));
    let t1: f32 = (((a.q0.x * v.y) + (a.q0.y * v.z)) - (a.q0.w * v.x));
    let t2: f32 = (((a.q0.w * v.z) + (a.q0.y * v.x)) + (a.q0.z * v.y));
    let t3: f32 = (((a.q0.y * v.y) - (a.q0.x * v.z)) - (a.q0.z * v.x));
    return vec3<f32>((-((((a.q0.x * t0) - (a.q0.w * t1)) - (a.q0.y * t2)) - (a.q0.z * t3))), ((((a.q0.w * t0) + (a.q0.x * t1)) + (a.q0.z * t2)) - (a.q0.y * t3)), (-((((a.q0.x * t3) + (a.q0.y * t1)) + (a.q0.z * t0)) - (a.q0.w * t2))));
}

// Layer-1 RatAlg: Unit Motor plane pushforward M Pi M~ (@PHY.GapVar)
fn pushforward_plane(a: Motor, pi: vec4<f32>) -> vec4<f32> {
    let t0: f32 = (((a.q0.x * pi.y) + (a.q0.y * pi.z)) - (a.q0.w * pi.x));
    let t1: f32 = (((a.q0.w * pi.y) + (a.q0.x * pi.x)) - (a.q0.z * pi.z));
    let t2: f32 = (((a.q0.w * pi.z) + (a.q0.y * pi.x)) + (a.q0.z * pi.y));
    let t3: f32 = (((a.q0.x * pi.z) + (a.q0.z * pi.x)) - (a.q0.y * pi.y));
    return vec4<f32>(((((a.q0.w * t0) + (a.q0.x * t1)) + (a.q0.y * t2)) - (a.q0.z * t3)), ((((a.q0.x * t0) + (a.q0.y * t3)) + (a.q0.z * t2)) - (a.q0.w * t1)), ((((a.q0.w * t2) + (a.q0.x * t3)) + (a.q0.z * t1)) - (a.q0.y * t0)), ((((((((a.q0.w * ((((a.q0.w * pi.w) + (a.q1.w * pi.z)) + (a.q1.x * pi.y)) - (a.q1.y * pi.x))) + (a.q0.x * ((((a.q0.x * pi.w) + (a.q1.x * pi.x)) + (a.q1.y * pi.y)) + (a.q1.z * pi.z)))) + (a.q0.y * ((((a.q0.y * pi.w) + (a.q1.w * pi.x)) + (a.q1.y * pi.z)) - (a.q1.z * pi.y)))) + (a.q1.w * t2)) + (a.q1.x * t1)) + (a.q1.y * t0)) + (a.q1.z * t3)) - (a.q0.z * ((((a.q1.x * pi.z) - (a.q0.z * pi.w)) - (a.q1.w * pi.y)) - (a.q1.z * pi.x)))));
}

// Layer-1 RatAlg: Signed plane-point join (Pi v P(p))_0 (@PGA.JoinLaws)
fn plane_join_point(pi: vec4<f32>, p: vec3<f32>) -> f32 {
    return (((pi.w + (p.x * pi.x)) + (p.y * pi.y)) + (p.z * pi.z));
}

// Layer-1 RatAlg: Exact rational PGA edge-plane intersection (Pa v Pb) ^ Pi (@PGA.Clip)
fn clip_edge_pt_pga(pi: vec4<f32>, pa: vec3<f32>, pb: vec3<f32>) -> vec3<f32> {
    let b0: bool = ((pb.x < pa.x) || ((pb.x == pa.x) && ((pb.y < pa.y) || ((pb.y == pa.y) && (pb.z < pa.z)))));
    let t1: f32 = select(pb.x, pa.x, b0);
    let t2: f32 = select(pb.y, pa.y, b0);
    let t3: f32 = select(pb.z, pa.z, b0);
    let t4: f32 = (((pi.w + (pi.x * t1)) + (pi.y * t2)) + (pi.z * t3));
    let t5: f32 = select(pa.x, pb.x, b0);
    let t6: f32 = select(pa.y, pb.y, b0);
    let t7: f32 = select(pa.z, pb.z, b0);
    let t8: f32 = (((pi.w + (pi.x * t5)) + (pi.y * t6)) + (pi.z * t7));
    let t9: f32 = (1.0 / (t4 + (-t8)));
    let t10: f32 = (t4 * t9);
    let t11: f32 = (t8 * t9);
    return vec3<f32>(((t10 * t5) - (t11 * t1)), ((t10 * t6) - (t11 * t2)), ((t10 * t7) - (t11 * t3)));
}

// Layer-1 RatAlg: 2-blade PGA line l = P(p) v D(v) (@PGA.RayDef)
fn make_ray_line(p: vec3<f32>, v: vec3<f32>) -> Bivector {
    return Bivector(
        vec3<f32>(v.x, v.y, v.z),
        vec3<f32>(((p.y * v.z) - (p.z * v.y)), (-((p.x * v.z) - (p.z * v.x))), ((p.x * v.y) - (p.y * v.x)))
    );
}

// Layer-1 RatAlg: Unit Motor line pullback M~ l M (@PGA.PullbackRay)
fn unit_motor_pullback_line(a: Motor, b: Bivector) -> Bivector {
    let t0: f32 = (((a.q0.y * b.e.z) - (a.q0.w * b.e.x)) - (a.q0.x * b.e.y));
    let t1: f32 = (((a.q0.x * b.e.x) + (a.q0.z * b.e.z)) - (a.q0.w * b.e.y));
    let t2: f32 = (((a.q0.w * b.e.z) + (a.q0.y * b.e.x)) + (a.q0.z * b.e.y));
    let t3: f32 = (((a.q0.x * b.e.z) + (a.q0.y * b.e.y)) - (a.q0.z * b.e.x));
    let t4: f32 = ((((((a.q0.x * b.i.x) + (a.q0.z * b.i.z)) + (a.q1.y * b.e.z)) - (a.q0.w * b.i.y)) - (a.q1.w * b.e.x)) - (a.q1.z * b.e.y));
    let t5: f32 = ((((((a.q0.w * b.i.z) + (a.q0.y * b.i.x)) + (a.q0.z * b.i.y)) + (a.q1.x * b.e.x)) + (a.q1.y * b.e.y)) + (a.q1.z * b.e.z));
    let t6: f32 = ((((((a.q0.x * b.i.z) + (a.q0.y * b.i.y)) + (a.q1.x * b.e.y)) - (a.q0.z * b.i.x)) - (a.q1.w * b.e.z)) - (a.q1.y * b.e.x));
    let t7: f32 = ((((((a.q0.w * b.i.x) + (a.q0.x * b.i.y)) + (a.q1.z * b.e.x)) - (a.q0.y * b.i.z)) - (a.q1.w * b.e.y)) - (a.q1.x * b.e.z));
    return Bivector(
        vec3<f32>(((((a.q0.w * t0) + (a.q0.x * t1)) + (a.q0.y * t2)) + (a.q0.z * t3)), (-((((a.q0.x * t0) + (a.q0.y * t3)) - (a.q0.w * t1)) - (a.q0.z * t2))), ((((a.q0.w * t2) + (a.q0.x * t3)) - (a.q0.y * t0)) - (a.q0.z * t1))),
        vec3<f32>(((((((((a.q0.x * t4) + (a.q0.y * t5)) + (a.q0.z * t6)) + (a.q1.x * t2)) + (a.q1.y * t3)) + (a.q1.z * t0)) - (a.q0.w * t7)) - (a.q1.w * t1)), ((((((((a.q0.w * t4) + (a.q0.x * t7)) + (a.q0.z * t5)) + (a.q1.w * t0)) + (a.q1.y * t2)) + (a.q1.z * t1)) - (a.q0.y * t6)) - (a.q1.x * t3)), ((((((((a.q0.w * t5) + (a.q0.x * t6)) + (a.q0.y * t7)) + (a.q1.z * t2)) - (a.q0.z * t4)) - (a.q1.w * t3)) - (a.q1.x * t0)) - (a.q1.y * t1)))
    );
}

// Layer-1 RatAlg: Exact rational 3-axis OBB support radius (@RST.GpuBVHDef, @GPH.BodyPartDef)
fn obb_world_aabb_half(a: Motor, h: vec3<f32>) -> vec3<f32> {
    let t0: f32 = (a.q0.w * a.q0.w);
    let t1: f32 = (a.q0.z * a.q0.z);
    let t2: f32 = (a.q0.x * a.q0.x);
    let t3: f32 = (a.q0.y * a.q0.y);
    let t4: f32 = (((t0 + t1) - t2) - t3);
    let t5: f32 = (-t4);
    let t6: f32 = select(t5, t4, (t5 < 0.0));
    let t7: f32 = (2.0 * (a.q0.w * a.q0.x));
    let t8: f32 = (2.0 * (a.q0.y * a.q0.z));
    let t9: f32 = (t7 + t8);
    let t10: f32 = select(t9, (-t9), (t9 < 0.0));
    let t11: f32 = (2.0 * (a.q0.x * a.q0.z));
    let t12: f32 = (2.0 * (a.q0.w * a.q0.y));
    let t13: f32 = (t11 - t12);
    let t14: f32 = (-t13);
    let t15: f32 = select(t14, t13, (t14 < 0.0));
    let t16: f32 = (t8 - t7);
    let t17: f32 = select(t16, (-t16), (t16 < 0.0));
    let t18: f32 = (((t2 + t1) - t0) - t3);
    let t19: f32 = select(t18, (-t18), (t18 < 0.0));
    let t20: f32 = (2.0 * (a.q0.w * a.q0.z));
    let t21: f32 = (2.0 * (a.q0.x * a.q0.y));
    let t22: f32 = (t20 + t21);
    let t23: f32 = select(t22, (-t22), (t22 < 0.0));
    let t24: f32 = (t12 + t11);
    let t25: f32 = select(t24, (-t24), (t24 < 0.0));
    let t26: f32 = (t21 - t20);
    let t27: f32 = (-t26);
    let t28: f32 = select(t27, t26, (t27 < 0.0));
    let t29: f32 = (((t3 + t1) - t0) - t2);
    let t30: f32 = (-t29);
    let t31: f32 = select(t30, t29, (t30 < 0.0));
    return vec3<f32>((((h.x * t6) + (h.y * t10)) + (h.z * t15)), (((h.x * t17) + (h.y * t19)) + (h.z * t23)), (((h.x * t25) + (h.y * t28)) + (h.z * t31)));
}

// Layer-1 RatAlg: PGA slab intersection (tEnter, tExit, hitFlag) (@PGA.RaySlab)
fn ray_slab_hit(b: Bivector, p: vec3<f32>, bMin: vec3<f32>, bMax: vec3<f32>, tMin: f32, tMax: f32) -> vec3<f32> {
    let b0: bool = (b.e.x == 0.0);
    let t1: f32 = select(b.e.x, 1.0, b0);
    let t2: f32 = (1.0 / t1);
    let t3: f32 = ((bMin.x - p.x) * t2);
    let t4: f32 = ((bMax.x - p.x) * t2);
    let t5: f32 = select(t4, t3, (t3 <= t4));
    let t6: f32 = select(t5, tMin, b0);
    let b7: bool = (b.e.y == 0.0);
    let t8: f32 = select(b.e.y, 1.0, b7);
    let t9: f32 = (1.0 / t8);
    let t10: f32 = ((bMin.y - p.y) * t9);
    let t11: f32 = ((bMax.y - p.y) * t9);
    let t12: f32 = select(t11, t10, (t10 <= t11));
    let t13: f32 = select(t12, tMin, b7);
    let b14: bool = (b.e.z == 0.0);
    let t15: f32 = select(b.e.z, 1.0, b14);
    let t16: f32 = (1.0 / t15);
    let t17: f32 = ((bMin.z - p.z) * t16);
    let t18: f32 = ((bMax.z - p.z) * t16);
    let t19: f32 = select(t18, t17, (t17 <= t18));
    let t20: f32 = select(t19, tMin, b14);
    let t21: f32 = select(t20, t13, (t13 >= t20));
    let t22: f32 = select(t21, t6, (t6 >= t21));
    let t23: f32 = select(t22, tMin, (tMin >= t22));
    let t24: f32 = select(t4, t3, (t3 >= t4));
    let t25: f32 = select(t24, tMax, b0);
    let t26: f32 = select(t11, t10, (t10 >= t11));
    let t27: f32 = select(t26, tMax, b7);
    let t28: f32 = select(t18, t17, (t17 >= t18));
    let t29: f32 = select(t28, tMax, b14);
    let t30: f32 = select(t29, t27, (t27 <= t29));
    let t31: f32 = select(t30, t25, (t25 <= t30));
    let t32: f32 = select(t31, tMax, (tMax <= t31));
    let t33: f32 = select(0.0, 1.0, ((((!b0) || ((p.x >= bMin.x) && (p.x <= bMax.x))) && (((!b7) || ((p.y >= bMin.y) && (p.y <= bMax.y))) && ((!b14) || ((p.z >= bMin.z) && (p.z <= bMax.z))))) && (t23 <= t32)));
    return vec3<f32>(t23, t32, t33);
}

// Layer-1 RatAlg: PGA ray-plane parameter (t, denom) (@PGA.RayPlaneTri)
fn ray_plane_param(b: Bivector, p: vec3<f32>, pi: vec4<f32>) -> vec2<f32> {
    let t0: f32 = (((b.e.x * pi.x) + (b.e.y * pi.y)) + (b.e.z * pi.z));
    let t1: f32 = (((((b.e.y * (((b.i.x * pi.z) - (b.e.y * pi.w)) - (b.i.z * pi.x))) - (b.e.x * (((b.e.x * pi.w) + (b.i.y * pi.z)) - (b.i.z * pi.y)))) - (b.e.z * (((b.e.z * pi.w) + (b.i.x * pi.y)) - (b.i.y * pi.x)))) - ((((b.e.x * p.x) + (b.e.y * p.y)) + (b.e.z * p.z)) * t0)) / ((((b.e.x * b.e.x) + (b.e.y * b.e.y)) + (b.e.z * b.e.z)) * t0));
    return vec2<f32>(t1, t0);
}

// Layer-1 RatAlg: Non-degenerate regressive bivector pairing <a, b> (@PGA.InertiaMap)
fn dual_pairing(a: Bivector, b: Bivector) -> f32 {
    return ((((((a.e.x * b.i.x) + (a.e.y * b.i.y)) + (a.e.z * b.i.z)) + (a.i.x * b.e.x)) + (a.i.y * b.e.y)) + (a.i.z * b.e.z));
}

// Layer-1 RatAlg: Body-frame diagonal dual inertia map I_body(B) (@PGA.InertiaMap)
fn apply_inertia_body(iner: vec4<f32>, b: Bivector) -> Bivector {
    return Bivector(
        vec3<f32>((b.i.x * iner.x), (b.i.y * iner.x), (b.i.z * iner.x)),
        vec3<f32>((b.e.x * iner.y), (b.e.y * iner.z), (b.e.z * iner.w))
    );
}

// Layer-1 RatAlg: Unified dynamic/static inverse inertia I_body^{-1}(l) (@PHY.GapVar)
fn apply_inv_inertia_inv(invIner: vec4<f32>, b: Bivector) -> Bivector {
    return Bivector(
        vec3<f32>((b.i.x * invIner.y), (b.i.y * invIner.z), (b.i.z * invIner.w)),
        vec3<f32>((b.e.x * invIner.x), (b.e.y * invIner.x), (b.e.z * invIner.x))
    );
}

// Layer-1 RatAlg: Rigid-body kinetic energy (1/2) <B, I_body(B)> (@PHY.InertiaLaws)
fn kinetic_energy_b(iner: vec4<f32>, b: Bivector) -> f32 {
    return (0.5 * ((((((b.e.x * (b.e.x * iner.y)) + (b.e.y * (b.e.y * iner.z))) + (b.e.z * (b.e.z * iner.w))) + (b.i.x * (b.i.x * iner.x))) + (b.i.y * (b.i.y * iner.x))) + (b.i.z * (b.i.z * iner.x))));
}

// Layer-1 RatAlg: World-to-body bivector pullback M~ b M (@PHY.GapVar)
fn world_to_body_biv(a: Motor, b: Bivector) -> Bivector {
    let t0: f32 = (((a.q0.y * b.e.z) - (a.q0.w * b.e.x)) - (a.q0.x * b.e.y));
    let t1: f32 = (((a.q0.x * b.e.x) + (a.q0.z * b.e.z)) - (a.q0.w * b.e.y));
    let t2: f32 = (((a.q0.w * b.e.z) + (a.q0.y * b.e.x)) + (a.q0.z * b.e.y));
    let t3: f32 = (((a.q0.x * b.e.z) + (a.q0.y * b.e.y)) - (a.q0.z * b.e.x));
    let t4: f32 = ((((((a.q0.x * b.i.x) + (a.q0.z * b.i.z)) + (a.q1.y * b.e.z)) - (a.q0.w * b.i.y)) - (a.q1.w * b.e.x)) - (a.q1.z * b.e.y));
    let t5: f32 = ((((((a.q0.w * b.i.z) + (a.q0.y * b.i.x)) + (a.q0.z * b.i.y)) + (a.q1.x * b.e.x)) + (a.q1.y * b.e.y)) + (a.q1.z * b.e.z));
    let t6: f32 = ((((((a.q0.x * b.i.z) + (a.q0.y * b.i.y)) + (a.q1.x * b.e.y)) - (a.q0.z * b.i.x)) - (a.q1.w * b.e.z)) - (a.q1.y * b.e.x));
    let t7: f32 = ((((((a.q0.w * b.i.x) + (a.q0.x * b.i.y)) + (a.q1.z * b.e.x)) - (a.q0.y * b.i.z)) - (a.q1.w * b.e.y)) - (a.q1.x * b.e.z));
    return Bivector(
        vec3<f32>(((((a.q0.w * t0) + (a.q0.x * t1)) + (a.q0.y * t2)) + (a.q0.z * t3)), (-((((a.q0.x * t0) + (a.q0.y * t3)) - (a.q0.w * t1)) - (a.q0.z * t2))), ((((a.q0.w * t2) + (a.q0.x * t3)) - (a.q0.y * t0)) - (a.q0.z * t1))),
        vec3<f32>(((((((((a.q0.x * t4) + (a.q0.y * t5)) + (a.q0.z * t6)) + (a.q1.x * t2)) + (a.q1.y * t3)) + (a.q1.z * t0)) - (a.q0.w * t7)) - (a.q1.w * t1)), ((((((((a.q0.w * t4) + (a.q0.x * t7)) + (a.q0.z * t5)) + (a.q1.w * t0)) + (a.q1.y * t2)) + (a.q1.z * t1)) - (a.q0.y * t6)) - (a.q1.x * t3)), ((((((((a.q0.w * t5) + (a.q0.x * t6)) + (a.q0.y * t7)) + (a.q1.z * t2)) - (a.q0.z * t4)) - (a.q1.w * t3)) - (a.q1.x * t0)) - (a.q1.y * t1)))
    );
}

// Layer-1 RatAlg: World point velocity M (v + w x r) M~ (@LIE.Kinematics)
fn point_vel_world(a: Motor, b: Bivector, p: vec3<f32>) -> vec3<f32> {
    let t0: f32 = (0.5 * (((2.0 * (b.e.z * p.y)) - (2.0 * b.i.x)) - (2.0 * (b.e.y * p.z))));
    let t1: f32 = (0.5 * (((2.0 * b.i.y) + (2.0 * (b.e.z * p.x))) - (2.0 * (b.e.x * p.z))));
    let t2: f32 = (0.5 * (((2.0 * (b.e.y * p.x)) - (2.0 * b.i.z)) - (2.0 * (b.e.x * p.y))));
    let t3: f32 = (((a.q0.x * t0) - (a.q0.w * t1)) - (a.q0.z * t2));
    let t4: f32 = (((a.q0.w * t0) + (a.q0.x * t1)) - (a.q0.y * t2));
    let t5: f32 = (((a.q0.z * t1) - (a.q0.w * t2)) - (a.q0.y * t0));
    let t6: f32 = (((a.q0.x * t2) + (a.q0.y * t1)) + (a.q0.z * t0));
    return vec3<f32>((-((((a.q0.x * t3) - (a.q0.w * t4)) - (a.q0.y * t5)) - (a.q0.z * t6))), ((((a.q0.w * t3) + (a.q0.x * t4)) + (a.q0.z * t5)) - (a.q0.y * t6)), (-((((a.q0.x * t6) + (a.q0.y * t4)) + (a.q0.z * t3)) - (a.q0.w * t5))));
}

// Layer-1 RatAlg: Catto 1-step Newton implicit gyro (w_next, det K) (@PHY.CattoDef)
fn catto_gyro_omega(iner: vec4<f32>, dt: f32, tauExt: vec3<f32>, w0: vec3<f32>) -> vec4<f32> {
    let t0: f32 = (dt * (iner.y - iner.w));
    let t1: f32 = (w0.x * t0);
    let t2: f32 = (dt * (iner.z - iner.y));
    let t3: f32 = (w0.x * t2);
    let t4: f32 = ((iner.w * iner.z) - (t1 * t3));
    let t5: f32 = (dt * (tauExt.x + ((iner.z - iner.w) * (w0.y * w0.z))));
    let t6: f32 = (dt * (iner.w - iner.z));
    let t7: f32 = (w0.z * t6);
    let t8: f32 = (w0.y * t6);
    let t9: f32 = (dt * (tauExt.z + ((iner.y - iner.z) * (w0.x * w0.y))));
    let t10: f32 = (dt * (tauExt.y + ((iner.w - iner.y) * (w0.x * w0.z))));
    let t11: f32 = (w0.y * t2);
    let t12: f32 = (w0.z * t0);
    let t13: f32 = ((t1 * t11) - (iner.w * t12));
    let t14: f32 = ((t3 * t12) - (iner.z * t11));
    let t15: f32 = (((iner.y * t4) + (t13 * t7)) + (t14 * t8));
    let t16: f32 = (1.0 / t15);
    return vec4<f32>((w0.x + ((((t4 * t5) + (((t1 * t7) - (iner.z * t8)) * t9)) + (((t3 * t8) - (iner.w * t7)) * t10)) * t16)), (w0.y + ((((((iner.w * iner.y) - (t8 * t11)) * t10) + (t13 * t5)) + (((t8 * t12) - (iner.y * t1)) * t9)) * t16)), (w0.z + ((((((iner.y * iner.z) - (t7 * t12)) * t9) + (t14 * t5)) + (((t11 * t7) - (iner.y * t3)) * t10)) * t16)), t15);
}

// Layer-1 RatAlg: Two-body speculative gap g(M_A, M_B) = (M_B Pi_B M_B~ v M_A P(r_A) M_A~)_0 (@PHY.GapVar)
fn speculative_gap(a: Motor, b: Motor, pi: vec4<f32>, p: vec3<f32>) -> f32 {
    let t0: f32 = (((b.q0.w * pi.z) + (b.q0.y * pi.x)) + (b.q0.z * pi.y));
    let t1: f32 = (((b.q0.w * pi.y) + (b.q0.x * pi.x)) - (b.q0.z * pi.z));
    let t2: f32 = (((b.q0.x * pi.y) + (b.q0.y * pi.z)) - (b.q0.w * pi.x));
    let t3: f32 = (((b.q0.x * pi.z) + (b.q0.z * pi.x)) - (b.q0.y * pi.y));
    let t4: f32 = (((a.q1.x + (a.q0.z * p.z)) - (a.q0.w * p.y)) - (a.q0.x * p.x));
    let t5: f32 = ((((a.q0.x * p.y) + (a.q0.y * p.z)) - a.q1.y) - (a.q0.w * p.x));
    let t6: f32 = ((((a.q0.w * p.z) + (a.q0.y * p.x)) + (a.q0.z * p.y)) - a.q1.w);
    let t7: f32 = (((a.q1.z + (a.q0.y * p.y)) - (a.q0.x * p.z)) - (a.q0.z * p.x));
    return (((((((((((b.q0.w * ((((b.q0.w * pi.w) + (b.q1.w * pi.z)) + (b.q1.x * pi.y)) - (b.q1.y * pi.x))) + (b.q0.x * ((((b.q0.x * pi.w) + (b.q1.x * pi.x)) + (b.q1.y * pi.y)) + (b.q1.z * pi.z)))) + (b.q0.y * ((((b.q0.y * pi.w) + (b.q1.w * pi.x)) + (b.q1.y * pi.z)) - (b.q1.z * pi.y)))) + (b.q1.w * t0)) + (b.q1.x * t1)) + (b.q1.y * t2)) + (b.q1.z * t3)) + (((((b.q0.x * t2) + (b.q0.y * t3)) + (b.q0.z * t0)) - (b.q0.w * t1)) * ((((((((a.q0.w * a.q1.x) + (a.q0.w * t4)) + (a.q0.x * t5)) + (a.q0.z * t6)) - (a.q0.x * a.q1.y)) - (a.q0.y * a.q1.z)) - (a.q0.y * t7)) - (a.q0.z * a.q1.w)))) - (b.q0.z * ((((b.q1.x * pi.z) - (b.q0.z * pi.w)) - (b.q1.w * pi.y)) - (b.q1.z * pi.x)))) - (((((b.q0.w * t0) + (b.q0.x * t3)) + (b.q0.z * t1)) - (b.q0.y * t2)) * ((((((((a.q0.w * a.q1.w) + (a.q0.x * a.q1.z)) + (a.q0.x * t7)) + (a.q0.y * t5)) + (a.q0.z * a.q1.x)) + (a.q0.z * t4)) - (a.q0.w * t6)) - (a.q0.y * a.q1.y)))) - (((((b.q0.w * t2) + (b.q0.x * t1)) + (b.q0.y * t0)) - (b.q0.z * t3)) * ((((((((a.q0.w * a.q1.y) + (a.q0.x * a.q1.x)) + (a.q0.x * t4)) + (a.q0.y * a.q1.w)) - (a.q0.w * t5)) - (a.q0.y * t6)) - (a.q0.z * a.q1.z)) - (a.q0.z * t7))));
}

// Layer-1 RatAlg: Effective inverse mass w = <I^{-1}(l), l> (@PHY.GapVar)
fn effective_inv_mass_inv(invIner: vec4<f32>, b: Bivector) -> f32 {
    return ((((((b.e.x * (b.e.x * invIner.x)) + (b.e.y * (b.e.y * invIner.x))) + (b.e.z * (b.e.z * invIner.x))) + (b.i.x * (b.i.x * invIner.y))) + (b.i.y * (b.i.y * invIner.z))) + (b.i.z * (b.i.z * invIner.w)));
}

// Layer-1 RatAlg: Unilateral normal XPBD update (lamNew, dLam) (@PHY.XPBDUpdate(1))
fn xpbd_normal_delta(g: f32, lamOld: f32, wA: f32, wB: f32, alphaT: f32) -> vec2<f32> {
    let t0: f32 = ((-(g + (alphaT * lamOld))) / ((alphaT + wA) + wB));
    let t1: f32 = (lamOld + t0);
    let t2: f32 = select(t1, 0.0, (0.0 >= t1));
    return vec2<f32>(t2, (t2 - lamOld));
}

// Layer-1 RatAlg: Gated one-sided non-negative restitution impulse j_n >= 0 (@PHY.Inelastic)
fn one_sided_restitution_j(lamN: f32, vnPre: f32, vn: f32, e: f32, gravG: f32, dt: f32, wA: f32, wB: f32) -> f32 {
    let t0: f32 = select(vnPre, (-vnPre), (vnPre < 0.0));
    let t1: f32 = select(e, 0.0, (t0 <= (2.0 * (dt * gravG))));
    let t2: f32 = (-(vnPre * t1));
    let t3: f32 = select(t2, 0.0, (0.0 >= t2));
    let t4: f32 = (t3 - vn);
    let t5: f32 = select(t4, 0.0, (0.0 >= t4));
    let t6: f32 = (wA + wB);
    let t7: f32 = select(1.0, t6, (t6 > 0.0));
    let t8: f32 = (t5 / t7);
    let t9: f32 = select(0.0, t8, (lamN > 0.0));
    return t9;
}


// Layer-2 RealAlg: Exact Study projection & unit Spin(3,0,1) cleanup (@NSA.UnlockSpin)
fn spin_normalize(a: Motor) -> Motor {
    let t0: f32 = ((((a.q0.w * a.q0.w) + (a.q0.x * a.q0.x)) + (a.q0.y * a.q0.y)) + (a.q0.z * a.q0.z));
    let t1: f32 = sqrt(t0);
    let t2: f32 = (1.0 / t1);
    let t3: f32 = ((2.0 * ((((a.q0.x * a.q1.w) - (a.q0.w * a.q1.z)) - (a.q0.y * a.q1.x)) - (a.q0.z * a.q1.y))) / (2.0 * t0));
    let t4: f32 = (t2 * t3);
    return Motor(
        vec4<f32>((a.q0.x * t2), (a.q0.y * t2), (a.q0.z * t2), (a.q0.w * t2)),
        vec4<f32>(((a.q0.y * t4) + (a.q1.x * t2)), ((a.q0.z * t4) + (a.q1.y * t2)), ((a.q0.w * t4) + (a.q1.z * t2)), ((a.q1.w * t2) - (a.q0.x * t4)))
    );
}

// Layer-3 TransAlg: Double-cover-guarded logarithmic velocity recovery (@LIE.VelRecovery)
fn vel_recovery(dt: f32, a: Motor, b: Motor) -> Bivector {
    let t0: f32 = ((((a.q0.w * b.q0.w) + (a.q0.x * b.q0.x)) + (a.q0.y * b.q0.y)) + (a.q0.z * b.q0.z));
    let b1: bool = (t0 < 0.0);
    let t2: f32 = ((((a.q0.x * b.q0.y) + (a.q0.z * b.q0.w)) - (a.q0.w * b.q0.z)) - (a.q0.y * b.q0.x));
    let t3: f32 = select(t2, (-t2), b1);
    let t4: f32 = ((((a.q0.w * b.q0.y) + (a.q0.x * b.q0.z)) - (a.q0.y * b.q0.w)) - (a.q0.z * b.q0.x));
    let t5: f32 = select(t4, (-t4), b1);
    let t6: f32 = ((((a.q0.x * b.q0.w) + (a.q0.y * b.q0.z)) - (a.q0.w * b.q0.x)) - (a.q0.z * b.q0.y));
    let t7: f32 = select(t6, (-t6), b1);
    let t8: f32 = (((t5 * t5) + (t7 * t7)) + (t3 * t3));
    let t9: f32 = select(t0, (-t0), b1);
    let b10: bool = ((t8 < 0.01) && (t9 > 0.0));
    let t11: f32 = select(t8, 0.0, (0.0 >= t8));
    let t12: f32 = sqrt(t11);
    let t13: f32 = select(1.00000000e-7, t12, (t12 >= 1.00000000e-7));
    let t14: f32 = select(t13, 1.0, b10);
    let t15: f32 = select(t14, 0.0, b10);
    let t16: f32 = select(t9, 1.0, b10);
    let t17: f32 = atan2(t15, t16);
    let t18: f32 = (t17 / t14);
    let t19: f32 = select(t18, (1.0 + ((0.166666667 + ((0.075 + ((0.0446428571 + ((0.0303819444 + (0.0223721591 * t8)) * t8)) * t8)) * t8)) * t8)), b10);
    let t20: f32 = (2.0 / dt);
    let t21: f32 = ((((((((a.q0.x * b.q1.w) + (a.q1.w * b.q0.x)) - (a.q0.w * b.q1.z)) - (a.q0.y * b.q1.x)) - (a.q0.z * b.q1.y)) - (a.q1.x * b.q0.y)) - (a.q1.y * b.q0.z)) - (a.q1.z * b.q0.w));
    let t22: f32 = select(t21, (-t21), b1);
    let t23: f32 = select(1.00000000e-10, t8, (t8 >= 1.00000000e-10));
    let t24: f32 = select(t23, 1.0, b10);
    let t25: f32 = ((1.0 - (t18 * t9)) / t24);
    let t26: f32 = select(t25, (0.333333333 + ((0.133333333 + ((0.0761904762 + ((0.0507936508 + ((0.0369408369 + (0.0284160284 * t8)) * t8)) * t8)) * t8)) * t8)), b10);
    let t27: f32 = (t22 * t26);
    let t28: f32 = ((((((((a.q0.x * b.q1.x) + (a.q0.y * b.q1.w)) + (a.q0.z * b.q1.z)) + (a.q1.y * b.q0.w)) - (a.q0.w * b.q1.y)) - (a.q1.w * b.q0.y)) - (a.q1.x * b.q0.x)) - (a.q1.z * b.q0.z));
    let t29: f32 = select(t28, (-t28), b1);
    let t30: f32 = ((((((((a.q0.w * b.q1.x) + (a.q0.x * b.q1.y)) + (a.q0.z * b.q1.w)) + (a.q1.z * b.q0.y)) - (a.q0.y * b.q1.z)) - (a.q1.w * b.q0.z)) - (a.q1.x * b.q0.w)) - (a.q1.y * b.q0.x));
    let t31: f32 = select(t30, (-t30), b1);
    let t32: f32 = ((((((((a.q0.w * b.q1.w) + (a.q0.x * b.q1.z)) + (a.q0.y * b.q1.y)) + (a.q1.x * b.q0.z)) - (a.q0.z * b.q1.x)) - (a.q1.w * b.q0.w)) - (a.q1.y * b.q0.y)) - (a.q1.z * b.q0.x));
    let t33: f32 = select(t32, (-t32), b1);
    return Bivector(
        vec3<f32>((-((t3 * t19) * t20)), (-((t5 * t19) * t20)), (-((t7 * t19) * t20))),
        vec3<f32>((-(((t27 * t3) + (t29 * t19)) * t20)), (-(((t27 * t5) + (t31 * t19)) * t20)), (-(((t27 * t7) + (t33 * t19)) * t20)))
    );
}


// ---------------------------------------------------------------------------
// Pure Helper Utilities (Bijective perm32, Bivector/OBB Arithmetic)
// ---------------------------------------------------------------------------
fn id_motor() -> Motor { return Motor(vec4<f32>(1.0, 0.0, 0.0, 0.0), vec4<f32>(0.0)); }
fn zero_biv() -> Bivector { return Bivector(vec3<f32>(0.0), vec3<f32>(0.0)); }
fn biv_add(a: Bivector, b: Bivector) -> Bivector { return Bivector(a.e + b.e, a.i + b.i); }
fn biv_scale(s: f32, b: Bivector) -> Bivector { return Bivector(s * b.e, s * b.i); }

// Strictly bijective 32-bit mixing permutation (@GPU.PermMISColor(1))
fn perm32(x0: u32) -> u32 {
    var x = x0 ^ (x0 >> 16u);
    x = x * 0x7FEB352Du;
    x = x ^ (x >> 15u);
    x = x * 0x846CA68Bu;
    return x ^ (x >> 16u);
}

fn pack_pair_key(a: u32, b: u32) -> u32 {
    let lo = min(a, b);
    let hi = max(a, b);
    return (lo << 16u) | (hi & 0xFFFFu);
}

fn cayley_4step(b: Bivector) -> Motor {
    let stepB = Bivector(b.e * 0.25, b.i * 0.25);
    let u = cayley_step(stepB);
    let u2 = motor_mul(u, u);
    return motor_mul(u2, u2);
}

fn vec3_comp(v: vec3<f32>, idx: i32) -> f32 {
    if (idx == 0) { return v.x; }
    if (idx == 1) { return v.y; }
    return v.z;
}

fn obb_axis_get(u0: vec3<f32>, u1: vec3<f32>, u2: vec3<f32>, idx: i32) -> vec3<f32> {
    if (idx == 0) { return u0; }
    if (idx == 1) { return u1; }
    return u2;
}

fn obb_support_r(u0: vec3<f32>, u1: vec3<f32>, u2: vec3<f32>, h: vec3<f32>, ax: vec3<f32>) -> f32 {
    return h.x * abs(dot(u0, ax)) + h.y * abs(dot(u1, ax)) + h.z * abs(dot(u2, ax));
}

fn clip_poly_plane(
    pl: vec4<f32>,
    srcPtr: ptr<function, array<vec3<f32>, 12>>, srcCnt: u32,
    dstPtr: ptr<function, array<vec3<f32>, 12>>
) -> u32 {
    var outCnt: u32 = 0u;
    if (srcCnt == 0u) { return 0u; }
    for (var i: u32 = 0u; i < srcCnt; i = i + 1u) {
        let pa  = (*srcPtr)[i];
        let pb  = (*srcPtr)[(i + 1u) % srcCnt];
        let da  = plane_join_point(pl, pa);
        let db  = plane_join_point(pl, pb);
        let inA = da >= 0.0;
        let inB = db >= 0.0;
        if (inA && inB) {
            if (outCnt < 12u) { (*dstPtr)[outCnt] = pb; outCnt += 1u; }
        } else if (inA && !inB) {
            let q = clip_edge_pt_pga(pl, pa, pb);
            if (outCnt < 12u) { (*dstPtr)[outCnt] = q; outCnt += 1u; }
        } else if (!inA && inB) {
            let q = clip_edge_pt_pga(pl, pa, pb);
            if (outCnt < 12u) { (*dstPtr)[outCnt] = q; outCnt += 1u; }
            if (outCnt < 12u) { (*dstPtr)[outCnt] = pb; outCnt += 1u; }
        }
    }
    return outCnt;
}

fn build_reduced_manifold(
    bodyA: u32, bodyB: u32,
    piB: vec4<f32>, nW: vec3<f32>, mARev: Motor,
    candsPtr: ptr<function, array<vec4<f32>, 12>>, candCnt: u32
) -> ManifoldItem {
    var chosen: array<u32, 4> = array<u32, 4>(0u, 1u, 2u, 3u);
    var outCnt: u32 = candCnt;
    if (candCnt > 4u) {
        var i0: u32 = 0u;
        var minG: f32 = (*candsPtr)[0u].w;
        for (var i: u32 = 1u; i < candCnt; i += 1u) {
            if ((*candsPtr)[i].w < minG) { minG = (*candsPtr)[i].w; i0 = i; }
        }
        let q0 = (*candsPtr)[i0].xyz;
        var i1: u32 = 0u;
        var maxD2: f32 = -1.0;
        for (var i: u32 = 0u; i < candCnt; i += 1u) {
            if (i == i0) { continue; }
            let d = (*candsPtr)[i].xyz - q0;
            let d2 = dot(d, d);
            if (d2 > maxD2) { maxD2 = d2; i1 = i; }
        }
        let q1 = (*candsPtr)[i1].xyz;
        var i2: u32 = 0u;
        var maxA2: f32 = -1.0;
        for (var i: u32 = 0u; i < candCnt; i += 1u) {
            if (i == i0 || i == i1) { continue; }
            let area = abs(dot(cross(q1 - q0, (*candsPtr)[i].xyz - q0), nW));
            if (area > maxA2) { maxA2 = area; i2 = i; }
        }
        let q2 = (*candsPtr)[i2].xyz;
        let a012 = dot(cross(q1 - q0, q2 - q0), nW);
        let qa = q0;
        let qb = select(q2, q1, a012 >= 0.0);
        let qc = select(q1, q2, a012 >= 0.0);
        let baseA = abs(a012);
        var i3: u32 = 0u;
        var maxH4: f32 = -1.0;
        for (var i: u32 = 0u; i < candCnt; i += 1u) {
            if (i == i0 || i == i1 || i == i2) { continue; }
            let q = (*candsPtr)[i].xyz;
            let e0 = max(0.0, -dot(cross(qb - qa, q - qa), nW));
            let e1 = max(0.0, -dot(cross(qc - qb, q - qb), nW));
            let e2 = max(0.0, -dot(cross(qa - qc, q - qc), nW));
            let h4 = baseA + e0 + e1 + e2;
            if (h4 > maxH4) { maxH4 = h4; i3 = i; }
        }
        chosen = array<u32, 4>(i0, i1, i2, i3);
        outCnt = 4u;
    }
    var item: ManifoldItem;
    item.infoU  = vec4<u32>(bodyA, bodyB, outCnt, 1u);
    item.planeB = piB;
    var penInit: f32 = 0.0;
    for (var k: u32 = 0u; k < 4u; k += 1u) {
        if (k < outCnt) {
            let cand = (*candsPtr)[chosen[k]];
            penInit = max(penInit, max(0.0, -cand.w));
            let rA = unit_motor_apply_point(mARev, cand.xyz);
            item.pts[k] = ContactPtBuf(vec4<f32>(rA, 0.0), vec4<f32>(cand.xyz, cand.w), vec4<f32>(0.0));
        } else {
            item.pts[k] = ContactPtBuf(vec4<f32>(0.0), vec4<f32>(0.0), vec4<f32>(0.0));
        }
    }
    item.normW  = vec4<f32>(nW, penInit);
    return item;
}

// ===========================================================================
// Stage 0: Pure-PGA Camera Update, 3-Scene Initialization & Kinematic Control
// ===========================================================================
@group(0) @binding(0) var<uniform> s0Params: FrameParams;
@group(0) @binding(1) var<storage, read_write> s0Bodies: BodySoA;
@group(0) @binding(2) var<storage, read_write> s0Tel: TelemetryBuf;

fn s0_set_body(idx: u32, m: Motor, h: vec3<f32>, mass: f32, role: u32) {
    s0Bodies.m[idx]     = m;
    s0Bodies.mPrev[idx] = m;
    s0Bodies.bE[idx]    = vec4<f32>(0.0, 0.0, 0.0, 1.0);
    s0Bodies.bI[idx]    = vec4<f32>(0.0, 0.0, 0.0, 0.0);
    s0Bodies.bPreE[idx] = vec4<f32>(0.0);
    s0Bodies.bPreI[idx] = vec4<f32>(0.0);
    s0Bodies.half[idx]  = vec4<f32>(h, mass);
    if (role == 1u) {
        let j1 = (mass / 3.0) * (h.y * h.y + h.z * h.z);
        let j2 = (mass / 3.0) * (h.z * h.z + h.x * h.x);
        let j3 = (mass / 3.0) * (h.x * h.x + h.y * h.y);
        s0Bodies.iner[idx]    = vec4<f32>(mass, j1, j2, j3);
        s0Bodies.invIner[idx] = vec4<f32>(1.0 / mass, 1.0 / j1, 1.0 / j2, 1.0 / j3);
    } else {
        s0Bodies.iner[idx]    = vec4<f32>(0.0);
        s0Bodies.invIner[idx] = vec4<f32>(0.0);
    }
    s0Bodies.aabbMin[idx] = vec4<f32>(0.0);
    s0Bodies.aabbMax[idx] = vec4<f32>(0.0, 0.0, 0.0, f32(role));
}

@compute @workgroup_size(1, 1, 1)
fn stage0_init_and_cam() {
    let scenario = u32(s0Params.viewport.z + 0.5);
    let resetReq = (s0Params.flags0.x > 0.5) || (s0Bodies.metaU.w == 0u);
    let isPaused = s0Params.flags0.y > 0.5;
    let doStep   = s0Params.flags0.z > 0.5;
    let frameDt  = clamp(s0Params.simParams.z, 0.004, 0.033);
    let kinSpeed = clamp(s0Params.simParams.w, 0.0, 4.5);
    let kinMode  = u32(s0Params.flags1.x + 0.5);

    // Pure PGA camera orbit (ZERO 4x4 matrices)
    let camYaw   = s0Params.camOrbit.x;
    let camPitch = s0Params.camOrbit.y;
    let camDist  = s0Params.camOrbit.z;
    let focal    = s0Params.camOrbit.w;
    let mYaw     = cayley_4step(Bivector(vec3<f32>(0.0, -camYaw, 0.0), vec3<f32>(0.0)));
    let mPitch   = cayley_4step(Bivector(vec3<f32>(-camPitch, 0.0, 0.0), vec3<f32>(0.0)));
    let mCam     = motor_mul(mYaw, mPitch);
    var lookAt   = vec3<f32>(0.0, 3.10, 0.0);
    if (scenario == 1u) { lookAt = vec3<f32>(0.05, 0.92, 0.0); }
    if (scenario == 2u) { lookAt = vec3<f32>(0.0, 0.92, 0.0); }
    let camPos = lookAt + unit_motor_apply_dir(mCam, vec3<f32>(0.0, 0.0, camDist));
    s0Bodies.camMotor    = mCam;
    s0Bodies.camRev      = motor_rev(mCam);
    s0Bodies.camPosFocal = vec4<f32>(camPos, focal);

    if (resetReq) {
        var numBodies: u32 = 5u;
        var numDyn: u32    = 5u;
        var topIdx: f32    = 4.0;
        var idealTop: f32  = 4.68;
        var kinX0: f32     = -2.42;

        if (scenario == 0u) {
            // Scene 0: Exact 1x3x1 aspect-ratio anisotropic 5-tier tower (@GPH.JacobiContrast(2))
            // Half-extents (0.22, 0.66, 0.22) -> exact dimensionless Delassus W_ii = 8/5, eig = -3/2!
            numBodies = 5u;
            numDyn    = 5u;
            topIdx    = 4.0;
            let h131  = vec3<f32>(0.22, 0.66, 0.22);
            idealTop  = 9.0 * h131.y;
            for (var i: u32 = 0u; i < 5u; i += 1u) {
                let yC = h131.y + f32(i) * (2.0 * h131.y);
                s0_set_body(i, make_translator(vec3<f32>(0.0, yC, 0.0)), h131, 1.0, 1u);
            }
        } else if (scenario == 1u) {
            // Scene 1: 2D staggered 4x3 brick wall (12 dynamic) + 1 kinematic pusher (role = 2)
            numBodies = 13u;
            numDyn    = 12u;
            topIdx    = 10.0;
            let hBrk  = vec3<f32>(0.46, 0.24, 0.30);
            let dx    = 1.02;
            let dy    = 2.0 * hBrk.y + 0.002;
            idealTop  = hBrk.y + 2.0 * dy;
            for (var r: u32 = 0u; r < 3u; r += 1u) {
                let rowOff = select(0.0, 0.5 * dx, (r & 1u) == 1u);
                for (var c: u32 = 0u; c < 4u; c += 1u) {
                    let bi = r * 4u + c;
                    let xC = (f32(c) - 1.5) * dx + rowOff;
                    let yC = hBrk.y + f32(r) * dy;
                    s0_set_body(bi, make_translator(vec3<f32>(xC, yC, 0.0)), hBrk, 2.0, 1u);
                }
            }
            let hKin = vec3<f32>(0.30, 0.36, 0.36);
            kinX0    = -2.52;
            s0_set_body(12u, make_translator(vec3<f32>(kinX0, 0.68, 0.0)), hKin, 0.0, 2u);
        } else {
            // Scene 2: 3D 14-body pyramid (3x3 base + 2x2 mid + 1 apex)
            numBodies = 14u;
            numDyn    = 14u;
            topIdx    = 13.0;
            let hPyr  = vec3<f32>(0.44, 0.30, 0.44);
            let sx    = 0.98;
            let sz    = 0.98;
            let sy    = 2.0 * hPyr.y + 0.002;
            idealTop  = hPyr.y + 2.0 * sy;
            for (var r: u32 = 0u; r < 3u; r += 1u) {
                for (var c: u32 = 0u; c < 3u; c += 1u) {
                    let bi = r * 3u + c;
                    let xC = (f32(c) - 1.0) * sx;
                    let zC = (f32(r) - 1.0) * sz;
                    s0_set_body(bi, make_translator(vec3<f32>(xC, hPyr.y, zC)), hPyr, 2.0, 1u);
                }
            }
            for (var r: u32 = 0u; r < 2u; r += 1u) {
                for (var c: u32 = 0u; c < 2u; c += 1u) {
                    let bi = 9u + r * 2u + c;
                    let xC = (f32(c) - 0.5) * sx;
                    let zC = (f32(r) - 0.5) * sz;
                    s0_set_body(bi, make_translator(vec3<f32>(xC, hPyr.y + sy, zC)), hPyr, 2.0, 1u);
                }
            }
            s0_set_body(13u, make_translator(vec3<f32>(0.0, hPyr.y + 2.0 * sy, 0.0)), hPyr, 2.0, 1u);
        }

        // Distinct static body ID for ground floor plane (preserves injective pairKey)
        s0Bodies.metaU    = vec4<u32>(numBodies, numDyn, numBodies, 1u);
        s0Bodies.kinState = vec4<f32>(0.0, kinX0, topIdx, idealTop);
        s0Tel.metrics0    = vec4<f32>(0.0, 0.0, 0.0, idealTop);
        s0Tel.metrics1    = vec4<f32>(0.0, 0.0, 0.0, 0.0);
        s0Tel.metrics2    = vec4<f32>(0.0, 0.0, 0.0, 0.0);
        s0Tel.metrics3    = vec4<f32>(0.0, 0.0, 0.0, 1.0);
        s0Tel.histMeta    = vec4<u32>(0u, 0u, 0u, 0u);
        return;
    }

    // Drive kinematic pusher Twist in Scene 1 (read-only in Phases 2-4!)
    if (scenario == 1u && !isPaused && doStep && s0Tel.metrics2.w < 0.5) {
        let kinIdx = 12u;
        let posNow = unit_motor_apply_point(s0Bodies.m[kinIdx], vec3<f32>(0.0));
        var phase  = s0Bodies.kinState.x;
        var vx: f32 = 0.0;
        if (kinMode == 0u) {
            // Smooth auto-oscillating push into the left flank of the brick wall
            phase = phase + frameDt * max(0.25, kinSpeed * 0.72);
            let xTarget = -1.68 + 0.92 * sin(phase - 0.85);
            vx = clamp((xTarget - posNow.x) / frameDt, -kinSpeed, kinSpeed);
        } else if (kinMode == 1u) {
            // One-shot impulse ram triggered from HUD button
            if (s0Params.flags1.y > 0.5 && posNow.x < -0.55) {
                vx = kinSpeed;
            } else if (posNow.x > -2.38 && s0Params.flags1.y < 0.5) {
                vx = -0.8 * max(kinSpeed, 0.8);
            }
        } else {
            vx = 0.0;
        }
        s0Bodies.kinState.x = phase;
        s0Bodies.kinState.y = posNow.x;
        s0Bodies.bE[kinIdx] = vec4<f32>(0.0, 0.0, 0.0, 1.0);
        s0Bodies.bI[kinIdx] = vec4<f32>(vx, 0.0, 0.0, 0.0);
    }
}

// ===========================================================================
// Stage 1: Velocity+Spin-Expanded Speculative Broadphase + Blelloch Compact
//          (@GPH.BodyPartDef, @GPH.SpecBroadphase, @GPU.Compact, atomic 0)
// ===========================================================================
@group(0) @binding(0) var<uniform> s1Params: FrameParams;
@group(0) @binding(1) var<storage, read_write> s1Bodies: BodySoA;
@group(0) @binding(2) var<storage, read_write> s1Broad: BroadBuf;

var<workgroup> wgS1Scan: array<u32, 512>; // 2,048 B Blelloch scan

@compute @workgroup_size(256, 1, 1)
fn stage1_broadphase_spec(@builtin(local_invocation_index) lid: u32) {
    let nB      = min(s1Bodies.metaU.x, MAX_BODIES);
    let gravG   = clamp(s1Params.simParams.y, 0.5, 15.0);
    let frameDt = clamp(s1Params.simParams.z, 0.004, 0.033);

    // 1a. Compute velocity+spin-expanded speculative AABBs in parallel
    if (lid < nB) {
        let m    = s1Bodies.m[lid];
        let h    = s1Bodies.half[lid].xyz;
        let role = u32(s1Bodies.aabbMax[lid].w + 0.5);
        let vB   = s1Bodies.bI[lid].xyz;
        let wB   = s1Bodies.bE[lid].xyz;
        let vMag = sqrt(max(0.0, dot(vB, vB)));
        let wMag = sqrt(max(0.0, dot(wB, wB)));
        let hMag = sqrt(max(0.0, dot(h, h)));
        let gTerm = select(0.0, 0.5 * gravG * frameDt * frameDt, role == 1u);
        let effM  = SPEC_MARGIN + (vMag + wMag * hMag) * frameDt + gTerm;
        let cen   = unit_motor_apply_point(m, vec3<f32>(0.0));
        let halfA = obb_world_aabb_half(m, h) + vec3<f32>(effM);
        s1Bodies.aabbMin[lid] = vec4<f32>(cen - halfA, effM);
        s1Bodies.aabbMax[lid] = vec4<f32>(cen + halfA, f32(role));
    }
    storageBarrier();

    // 1b. Canonical ascending pair (i < j) overlap evaluation (N <= 24 -> <= 276 pairs < 512)
    let totalPairs = select(0u, (nB * (nB - 1u)) >> 1u, nB >= 2u);
    for (var k: u32 = lid; k < 512u; k += 256u) {
        var flag: u32 = 0u;
        var pKey: u32 = 0u;
        if (k < totalPairs) {
            // Decode (i, j) with 0 <= i < j < nB deterministically
            var i: u32 = 0u;
            var rem: u32 = k;
            loop {
                let rowLen = (nB - 1u) - i;
                if (rem < rowLen) { break; }
                rem -= rowLen;
                i += 1u;
            }
            let j = i + 1u + rem;
            let roleI = u32(s1Bodies.aabbMax[i].w + 0.5);
            let roleJ = u32(s1Bodies.aabbMax[j].w + 0.5);
            if (roleI == 1u || roleJ == 1u) {
                let minI = s1Bodies.aabbMin[i].xyz; let maxI = s1Bodies.aabbMax[i].xyz;
                let minJ = s1Bodies.aabbMin[j].xyz; let maxJ = s1Bodies.aabbMax[j].xyz;
                let ov = (minI.x <= maxJ.x && minJ.x <= maxI.x)
                      && (minI.y <= maxJ.y && minJ.y <= maxI.y)
                      && (minI.z <= maxJ.z && minJ.z <= maxI.z);
                if (ov) {
                    flag = 1u;
                    pKey = pack_pair_key(i, j);
                }
            }
        }
        s1Broad.pairFlags[k]   = flag;
        s1Broad.pairKeysRaw[k] = pKey;
        wgS1Scan[k]            = flag;
    }

    // 1c. 512-element Blelloch exclusive scan + injective compaction (@GPU.Compact, atomic 0)
    var offset: u32 = 1u;
    for (var d: u32 = 256u; d > 0u; d = d >> 1u) {
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u;
            let bi = offset * (2u * lid + 2u) - 1u;
            wgS1Scan[bi] = wgS1Scan[bi] + wgS1Scan[ai];
        }
        offset = offset << 1u;
    }
    workgroupBarrier();
    if (lid == 0u) {
        s1Broad.header = vec4<u32>(wgS1Scan[511u], totalPairs, 0u, 0u);
        wgS1Scan[511u] = 0u;
    }
    for (var d: u32 = 1u; d < 512u; d = d << 1u) {
        offset = offset >> 1u;
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u;
            let bi = offset * (2u * lid + 2u) - 1u;
            let tmp = wgS1Scan[ai];
            wgS1Scan[ai] = wgS1Scan[bi];
            wgS1Scan[bi] = wgS1Scan[bi] + tmp;
        }
    }
    workgroupBarrier();
    for (var k: u32 = lid; k < 512u; k += 256u) {
        if (s1Broad.pairFlags[k] == 1u) {
            s1Broad.candPairs[wgS1Scan[k]] = s1Broad.pairKeysRaw[k];
        }
    }
}

// ===========================================================================
// Stage 2a: Parallel OBB SAT + 4-Side @PGA.Clip Narrowphase + Distinct-ID Floor
//           (@GPH.ParNarrowphase, Disjoint R/W, atomic 0)
// ===========================================================================
@group(0) @binding(0) var<storage, read> s2aBodies: BodySoA;
@group(0) @binding(1) var<storage, read> s2aBroad: BroadBuf;
@group(0) @binding(2) var<storage, read_write> s2aCand: CandMfBuf;

// Normalize manifold so dynamic body is ALWAYS bodyA and static/kinematic is bodyB
fn s2a_normalize_dyn_a(rawMf: ManifoldItem) -> ManifoldItem {
    let iA = rawMf.infoU.x;
    let iB = rawMf.infoU.y;
    let nB = s2aBodies.metaU.x;
    let dynA = (iA < nB) && (u32(s2aBodies.aabbMax[iA].w + 0.5) == 1u);
    let dynB = (iB < nB) && (u32(s2aBodies.aabbMax[iB].w + 0.5) == 1u);
    if (dynA || !dynB) { return rawMf; }
    let mOldA = s2aBodies.m[iA];
    let mOldB = s2aBodies.m[iB];
    let nPts  = rawMf.infoU.z;
    let nWOld = rawMf.normW.xyz;
    let nWNew = -nWOld;
    var pAvg = vec3<f32>(0.0);
    for (var k: u32 = 0u; k < nPts; k += 1u) {
        pAvg += unit_motor_apply_point(mOldA, rawMf.pts[k].rA.xyz);
    }
    pAvg = pAvg / max(f32(nPts), 1.0);
    let mNewBRev = motor_rev(mOldA);
    let mNewARev = motor_rev(mOldB);
    let nBNew    = unit_motor_apply_dir(mNewBRev, nWNew);
    let rBRef    = unit_motor_apply_point(mNewBRev, pAvg);
    let piBNew   = vec4<f32>(nBNew, -dot(nBNew, rBRef));
    var outMf: ManifoldItem;
    outMf.infoU  = vec4<u32>(iB, iA, nPts, 1u);
    outMf.planeB = piBNew;
    var penInit: f32 = 0.0;
    for (var k: u32 = 0u; k < 4u; k += 1u) {
        if (k < nPts) {
            let pKW  = unit_motor_apply_point(mOldA, rawMf.pts[k].rA.xyz);
            let gK   = speculative_gap(mOldA, mOldB, rawMf.planeB, rawMf.pts[k].rA.xyz);
            penInit  = max(penInit, max(0.0, -gK));
            let rel  = pKW - pAvg;
            let tang = rel - nWOld * dot(rel, nWOld);
            let qKW  = pAvg + tang + nWNew * gK;
            let rAN  = unit_motor_apply_point(mNewARev, qKW);
            outMf.pts[k] = ContactPtBuf(vec4<f32>(rAN, 0.0), vec4<f32>(qKW, gK), vec4<f32>(0.0));
        } else {
            outMf.pts[k] = ContactPtBuf(vec4<f32>(0.0), vec4<f32>(0.0), vec4<f32>(0.0));
        }
    }
    outMf.normW  = vec4<f32>(nWNew, penInit);
    return outMf;
}

fn s2a_eval_obb_obb(biA: u32, biB: u32, margin: f32) -> ManifoldItem {
    var emptyMf: ManifoldItem;
    emptyMf.infoU = vec4<u32>(0u, 0u, 0u, 0u);
    let mA = s2aBodies.m[biA]; let mB = s2aBodies.m[biB];
    let hA = s2aBodies.half[biA].xyz; let hB = s2aBodies.half[biB].xyz;
    let cA = unit_motor_apply_point(mA, vec3<f32>(0.0));
    let cB = unit_motor_apply_point(mB, vec3<f32>(0.0));
    let u0 = unit_motor_apply_dir(mA, vec3<f32>(1.0, 0.0, 0.0));
    let u1 = unit_motor_apply_dir(mA, vec3<f32>(0.0, 1.0, 0.0));
    let u2 = unit_motor_apply_dir(mA, vec3<f32>(0.0, 0.0, 1.0));
    let v0 = unit_motor_apply_dir(mB, vec3<f32>(1.0, 0.0, 0.0));
    let v1 = unit_motor_apply_dir(mB, vec3<f32>(0.0, 1.0, 0.0));
    let v2 = unit_motor_apply_dir(mB, vec3<f32>(0.0, 0.0, 1.0));
    let dc = cA - cB;

    var bestScore: f32 = -1e9;
    var bestKind: i32  = 0;
    var bestIdx0: i32  = 0;
    var bestIdx1: i32  = 0;
    var bestNW: vec3<f32> = vec3<f32>(0.0, 1.0, 0.0);

    for (var j: i32 = 0; j < 3; j += 1) {
        let ax  = obb_axis_get(v0, v1, v2, j);
        let d   = dot(dc, ax);
        let sep = abs(d) - (obb_support_r(u0, u1, u2, hA, ax) + obb_support_r(v0, v1, v2, hB, ax));
        if (sep > margin) { return emptyMf; }
        if (sep > bestScore) {
            bestScore = sep; bestKind = 0; bestIdx0 = j;
            bestNW = select(-ax, ax, d >= 0.0);
        }
    }
    for (var i: i32 = 0; i < 3; i += 1) {
        let ax  = obb_axis_get(u0, u1, u2, i);
        let d   = dot(dc, ax);
        let sep = abs(d) - (obb_support_r(u0, u1, u2, hA, ax) + obb_support_r(v0, v1, v2, hB, ax));
        if (sep > margin) { return emptyMf; }
        if (sep > bestScore) {
            bestScore = sep; bestKind = 1; bestIdx0 = i;
            bestNW = select(-ax, ax, d >= 0.0);
        }
    }
    for (var i: i32 = 0; i < 3; i += 1) {
        let ui = obb_axis_get(u0, u1, u2, i);
        for (var j: i32 = 0; j < 3; j += 1) {
            let vj = obb_axis_get(v0, v1, v2, j);
            let cr = cross(ui, vj);
            let l2 = dot(cr, cr);
            if (l2 <= 1e-6) { continue; }
            let ax  = cr / sqrt(l2);
            let d   = dot(dc, ax);
            let sep = abs(d) - (obb_support_r(u0, u1, u2, hA, ax) + obb_support_r(v0, v1, v2, hB, ax));
            if (sep > margin) { return emptyMf; }
            let sc = sep - 1e-4;
            if (sc > bestScore) {
                bestScore = sc; bestKind = 2; bestIdx0 = i; bestIdx1 = j;
                bestNW = select(-ax, ax, d >= 0.0);
            }
        }
    }

    if (bestKind == 2) {
        let eA  = obb_axis_get(u0, u1, u2, bestIdx0);
        let eB  = obb_axis_get(v0, v1, v2, bestIdx1);
        let hEA = vec3_comp(hA, bestIdx0);
        let hEB = vec3_comp(hB, bestIdx1);
        var midA = cA;
        for (var k: i32 = 0; k < 3; k += 1) {
            if (k == bestIdx0) { continue; }
            let ax = obb_axis_get(u0, u1, u2, k);
            let hk = vec3_comp(hA, k);
            midA += ax * select(hk, -hk, dot(ax, bestNW) >= 0.0);
        }
        var midB = cB;
        for (var k: i32 = 0; k < 3; k += 1) {
            if (k == bestIdx1) { continue; }
            let ax = obb_axis_get(v0, v1, v2, k);
            let hk = vec3_comp(hB, k);
            midB += ax * select(-hk, hk, dot(ax, bestNW) >= 0.0);
        }
        let a0 = midA - eA * hEA; let a1 = midA + eA * hEA;
        let b0 = midB - eB * hEB; let b1 = midB + eB * hEB;
        let d1 = a1 - a0; let d2 = b1 - b0; let r = a0 - b0;
        let aa = dot(d1, d1); let ee = dot(d2, d2); let ff = dot(d2, r);
        let cc = dot(d1, r);  let bb = dot(d1, d2);
        let den = aa * ee - bb * bb;
        var s: f32 = 0.0;
        if (den > 1e-8) { s = clamp((bb * ff - cc * ee) / den, 0.0, 1.0); }
        var t: f32 = (bb * s + ff) / max(ee, 1e-8);
        if (t < 0.0) { t = 0.0; s = clamp(-cc / max(aa, 1e-8), 0.0, 1.0); }
        else if (t > 1.0) { t = 1.0; s = clamp((bb - cc) / max(aa, 1e-8), 0.0, 1.0); }
        let pA = a0 + d1 * s;
        let pB = b0 + d2 * t;
        let g  = dot(pA - pB, bestNW);
        if (g > margin) { return emptyMf; }
        let mARev = motor_rev(mA);
        let mBRev = motor_rev(mB);
        let rB    = unit_motor_apply_point(mBRev, pB);
        let nB    = unit_motor_apply_dir(mBRev, bestNW);
        let piB   = vec4<f32>(nB, -dot(nB, rB));
        var cands: array<vec4<f32>, 12>;
        cands[0u] = vec4<f32>(pA, g);
        return s2a_normalize_dyn_a(build_reduced_manifold(biA, biB, piB, bestNW, mARev, &cands, 1u));
    }

    var incIdx: u32 = biA;
    var ownIdx: u32 = biB;
    var nW: vec3<f32> = bestNW;
    if (bestKind == 1) {
        incIdx = biB;
        ownIdx = biA;
        nW     = -bestNW;
    }
    let mInc = s2aBodies.m[incIdx]; let hInc = s2aBodies.half[incIdx].xyz;
    let mOwn = s2aBodies.m[ownIdx]; let hOwn = s2aBodies.half[ownIdx].xyz;
    let cOwn = unit_motor_apply_point(mOwn, vec3<f32>(0.0));
    let o0 = unit_motor_apply_dir(mOwn, vec3<f32>(1.0, 0.0, 0.0));
    let o1 = unit_motor_apply_dir(mOwn, vec3<f32>(0.0, 1.0, 0.0));
    let o2 = unit_motor_apply_dir(mOwn, vec3<f32>(0.0, 0.0, 1.0));
    let cInc = unit_motor_apply_point(mInc, vec3<f32>(0.0));
    let i0 = unit_motor_apply_dir(mInc, vec3<f32>(1.0, 0.0, 0.0));
    let i1 = unit_motor_apply_dir(mInc, vec3<f32>(0.0, 1.0, 0.0));
    let i2 = unit_motor_apply_dir(mInc, vec3<f32>(0.0, 0.0, 1.0));

    let s1Idx = (bestIdx0 + 1) % 3;
    let s2Idx = (bestIdx0 + 2) % 3;
    let hOwnN = vec3_comp(hOwn, bestIdx0);
    let axS1  = obb_axis_get(o0, o1, o2, s1Idx);
    let axS2  = obb_axis_get(o0, o1, o2, s2Idx);
    let hS1   = vec3_comp(hOwn, s1Idx);
    let hS2   = vec3_comp(hOwn, s2Idx);

    var incFaceIdx: i32 = 0;
    var incFaceSgn: f32 = 1.0;
    var minDot: f32     = 1e9;
    for (var k: i32 = 0; k < 3; k += 1) {
        let ax = obb_axis_get(i0, i1, i2, k);
        let d  = dot(ax, nW);
        if (d < minDot)  { minDot = d;  incFaceIdx = k; incFaceSgn = 1.0; }
        if (-d < minDot) { minDot = -d; incFaceIdx = k; incFaceSgn = -1.0; }
    }
    let incN  = obb_axis_get(i0, i1, i2, incFaceIdx);
    let incS1 = obb_axis_get(i0, i1, i2, (incFaceIdx + 1) % 3);
    let incS2 = obb_axis_get(i0, i1, i2, (incFaceIdx + 2) % 3);
    let hIN   = vec3_comp(hInc, incFaceIdx);
    let hIS1  = vec3_comp(hInc, (incFaceIdx + 1) % 3);
    let hIS2  = vec3_comp(hInc, (incFaceIdx + 2) % 3);
    let fc    = cInc + incN * (incFaceSgn * hIN);
    let dS1   = incS1 * hIS1;
    let dS2   = incS2 * hIS2;

    var polyA: array<vec3<f32>, 12>;
    var polyB: array<vec3<f32>, 12>;
    polyA[0u] = fc - dS1 - dS2;
    polyA[1u] = fc + dS1 - dS2;
    polyA[2u] = fc + dS1 + dS2;
    polyA[3u] = fc - dS1 + dS2;
    var cnt: u32 = 4u;

    let pl0 = vec4<f32>(-axS1,  dot(axS1, cOwn) + hS1);
    let pl1 = vec4<f32>( axS1, -dot(axS1, cOwn) + hS1);
    let pl2 = vec4<f32>(-axS2,  dot(axS2, cOwn) + hS2);
    let pl3 = vec4<f32>( axS2, -dot(axS2, cOwn) + hS2);
    cnt = clip_poly_plane(pl0, &polyA, cnt, &polyB);
    cnt = clip_poly_plane(pl1, &polyB, cnt, &polyA);
    cnt = clip_poly_plane(pl2, &polyA, cnt, &polyB);
    cnt = clip_poly_plane(pl3, &polyB, cnt, &polyA);
    if (cnt == 0u) { return emptyMf; }

    let mOwnRev = motor_rev(mOwn);
    let nB      = unit_motor_apply_dir(mOwnRev, nW);
    let piB     = vec4<f32>(nB, -hOwnN);
    let piBW    = pushforward_plane(mOwn, piB);
    var cands: array<vec4<f32>, 12>;
    var candCnt: u32 = 0u;
    for (var k: u32 = 0u; k < cnt; k += 1u) {
        let q = polyA[k];
        let g = plane_join_point(piBW, q);
        if (g <= margin && candCnt < 12u) {
            cands[candCnt] = vec4<f32>(q, g);
            candCnt += 1u;
        }
    }
    if (candCnt == 0u) { return emptyMf; }
    return s2a_normalize_dyn_a(build_reduced_manifold(incIdx, ownIdx, piB, nW, motor_rev(mInc), &cands, candCnt));
}

fn s2a_eval_obb_floor(bi: u32, floorId: u32, margin: f32) -> ManifoldItem {
    var emptyMf: ManifoldItem;
    emptyMf.infoU = vec4<u32>(0u, 0u, 0u, 0u);
    if (u32(s2aBodies.aabbMax[bi].w + 0.5) != 1u) { return emptyMf; }
    let mA   = s2aBodies.m[bi];
    let h    = s2aBodies.half[bi].xyz;
    let mRev = motor_rev(mA);
    let pl   = vec4<f32>(0.0, 1.0, 0.0, 0.0);
    var cands: array<vec4<f32>, 12>;
    var candCnt: u32 = 0u;
    for (var sx: i32 = -1; sx <= 1; sx += 2) {
        for (var sy: i32 = -1; sy <= 1; sy += 2) {
            for (var sz: i32 = -1; sz <= 1; sz += 2) {
                let pW = unit_motor_apply_point(mA, vec3<f32>(f32(sx) * h.x, f32(sy) * h.y, f32(sz) * h.z));
                let g  = plane_join_point(pl, pW);
                if (g <= margin && candCnt < 12u) {
                    cands[candCnt] = vec4<f32>(pW, g);
                    candCnt += 1u;
                }
            }
        }
    }
    if (candCnt == 0u) { return emptyMf; }
    return build_reduced_manifold(bi, floorId, pl, pl.xyz, mRev, &cands, candCnt);
}

@compute @workgroup_size(256, 1, 1)
fn stage2a_narrowphase_eval(@builtin(local_invocation_index) lid: u32) {
    let qPairs  = min(s2aBroad.header.x, 224u);
    let nB      = min(s2aBodies.metaU.x, MAX_BODIES);
    let floorId = s2aBodies.metaU.z;
    let totalL  = min(qPairs + nB, MAX_CAND_MFS);
    if (lid == 0u) {
        s2aCand.header = vec4<u32>(totalL, 0u, 0u, 0u);
    }
    if (lid < totalL) {
        var item: ManifoldItem;
        if (lid < qPairs) {
            let pk = s2aBroad.candPairs[lid];
            let i  = pk >> 16u;
            let j  = pk & 0xFFFFu;
            let pMargin = s2aBodies.aabbMin[i].w + s2aBodies.aabbMin[j].w;
            item = s2a_eval_obb_obb(i, j, pMargin);
        } else {
            let bi = lid - qPairs;
            item = s2a_eval_obb_floor(bi, floorId, s2aBodies.aabbMin[bi].w);
        }
        s2aCand.mfFlags[lid] = item.infoU.w;
        s2aCand.candMfs[lid] = item;
    } else if (lid < MAX_CAND_MFS) {
        s2aCand.mfFlags[lid] = 0u;
    }
}

// ===========================================================================
// Stage 2b: Zero-Atomic Blelloch Compaction of Active Manifolds (@GPU.Compact)
// ===========================================================================
@group(0) @binding(0) var<storage, read> s2bCand: CandMfBuf;
@group(0) @binding(1) var<storage, read_write> s2bOut: ManifoldBuf;

var<workgroup> wgS2bScan: array<u32, 256>; // 1,024 B
var<workgroup> wgS2bPts:  array<u32, 256>; // 1,024 B

@compute @workgroup_size(256, 1, 1)
fn stage2b_compact_manifolds(@builtin(local_invocation_index) lid: u32) {
    let totalL = min(s2bCand.header.x, MAX_CAND_MFS);
    let flag = select(0u, s2bCand.mfFlags[lid], lid < totalL);
    let nPts = select(0u, s2bCand.candMfs[lid].infoU.z, flag == 1u);
    wgS2bScan[lid] = flag;
    wgS2bPts[lid]  = nPts;

    // Blelloch Up-Sweep on flags + tree reduction on total contact points
    var offset: u32 = 1u;
    for (var d: u32 = 128u; d > 0u; d = d >> 1u) {
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u;
            let bi = offset * (2u * lid + 2u) - 1u;
            wgS2bScan[bi] = wgS2bScan[bi] + wgS2bScan[ai];
            wgS2bPts[bi]  = wgS2bPts[bi]  + wgS2bPts[ai];
        }
        offset = offset << 1u;
    }
    workgroupBarrier();
    if (lid == 0u) {
        let totM = min(wgS2bScan[255u], MAX_MANIFOLDS);
        s2bOut.header = vec4<u32>(totM, wgS2bPts[255u], 0u, 0u);
        wgS2bScan[255u] = 0u;
    }
    // Blelloch Down-Sweep
    for (var d: u32 = 1u; d < 256u; d = d << 1u) {
        offset = offset >> 1u;
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u;
            let bi = offset * (2u * lid + 2u) - 1u;
            let tmp = wgS2bScan[ai];
            wgS2bScan[ai] = wgS2bScan[bi];
            wgS2bScan[bi] = wgS2bScan[bi] + tmp;
        }
    }
    workgroupBarrier();
    if (flag == 1u) {
        let dst = wgS2bScan[lid];
        if (dst < MAX_MANIFOLDS) {
            s2bOut.manifolds[dst] = s2bCand.candMfs[lid];
        }
    }
}

// ===========================================================================
// Stage 3: Fixed 2-Slot Dynamic Incidence Expansion -> Compact -> 4-Pass
//          Zero-Atomic Stable Radix Sort -> Adjacent-Diff CSR (@GPH.IncidenceCSR)
// ===========================================================================
@group(0) @binding(0) var<storage, read> s3Bodies: BodySoA;
@group(0) @binding(1) var<storage, read> s3Mfs: ManifoldBuf;
@group(0) @binding(2) var<storage, read_write> s3CSR: CSRBuf;

var<workgroup> wgS3Scan:   array<u32, 256>; // 1,024 B
var<workgroup> wgS3DigCnt: array<u32, 16>;  // 64 B
var<workgroup> wgS3DigOff: array<u32, 16>;  // 64 B (Total == 1,152 B << 16 KB)
var<workgroup> wgS3NumE:   u32;             // 4 B

@compute @workgroup_size(256, 1, 1)
fn stage3_build_incidence_csr(@builtin(local_invocation_index) lid: u32) {
    let nB  = min(s3Bodies.metaU.x, MAX_BODIES);
    let nMf = min(s3Mfs.header.x, MAX_MANIFOLDS);

    // Step 1: Fixed 2-slot dynamic incidence expansion (slot 2m = A_m, 2m+1 = B_m if dyn)
    var flag: u32 = 0u;
    var rawKey: u32 = 0u;
    let mIdx = lid >> 1u;
    if (mIdx < nMf) {
        let info = s3Mfs.manifolds[mIdx].infoU;
        let bId  = select(info.y, info.x, (lid & 1u) == 0u);
        let isDyn = (bId < nB) && (u32(s3Bodies.aabbMax[bId].w + 0.5) == 1u);
        if (isDyn) {
            flag   = 1u;
            rawKey = (bId << 16u) | (mIdx & 0xFFFFu);
        }
    }
    wgS3Scan[lid] = flag;

    // Step 2: Blelloch exclusive scan compaction -> s3CSR.keysA[0..numE-1]
    var offset: u32 = 1u;
    for (var d: u32 = 128u; d > 0u; d = d >> 1u) {
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u;
            let bi = offset * (2u * lid + 2u) - 1u;
            wgS3Scan[bi] = wgS3Scan[bi] + wgS3Scan[ai];
        }
        offset = offset << 1u;
    }
    workgroupBarrier();
    if (lid == 0u) {
        wgS3NumE     = wgS3Scan[255u];
        s3CSR.header = vec4<u32>(wgS3Scan[255u], 0u, 0u, 0u);
        wgS3Scan[255u] = 0u;
    }
    for (var d: u32 = 1u; d < 256u; d = d << 1u) {
        offset = offset >> 1u;
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u;
            let bi = offset * (2u * lid + 2u) - 1u;
            let tmp = wgS3Scan[ai];
            wgS3Scan[ai] = wgS3Scan[bi];
            wgS3Scan[bi] = wgS3Scan[bi] + tmp;
        }
    }
    workgroupBarrier();
    if (flag == 1u) {
        s3CSR.keysA[wgS3Scan[lid]] = rawKey;
    }
    if (lid < 32u) {
        s3CSR.incStart[lid] = 0u;
        s3CSR.incEnd[lid]   = 0u;
    }
    storageBarrier();
    let numE = workgroupUniformLoad(&wgS3NumE);

    // Step 3: 4-bit x 4-pass zero-atomic stable radix sort on upper 16 bits (body ID)
    for (var passIdx: u32 = 0u; passIdx < 4u; passIdx += 1u) {
        let shift = 16u + 4u * passIdx;
        let useA  = (passIdx & 1u) == 0u;
        let inR   = lid < numE;
        var myKey: u32 = 0u;
        var myDig: u32 = 99u;
        if (inR) {
            myKey = select(s3CSR.keysB[lid], s3CSR.keysA[lid], useA);
            myDig = (myKey >> shift) & 0xFu;
        }
        var myLocalRank: u32 = 0u;
        for (var dg: u32 = 0u; dg < 16u; dg += 1u) {
            wgS3Scan[lid] = select(0u, 1u, inR && myDig == dg);
            var offR: u32 = 1u;
            for (var s: u32 = 128u; s > 0u; s = s >> 1u) {
                workgroupBarrier();
                if (lid < s) {
                    let ai = offR * (2u * lid + 1u) - 1u;
                    let bi = offR * (2u * lid + 2u) - 1u;
                    wgS3Scan[bi] = wgS3Scan[bi] + wgS3Scan[ai];
                }
                offR = offR << 1u;
            }
            workgroupBarrier();
            if (lid == 0u) {
                wgS3DigCnt[dg] = wgS3Scan[255u];
                wgS3Scan[255u] = 0u;
            }
            for (var s: u32 = 1u; s < 256u; s = s << 1u) {
                offR = offR >> 1u;
                workgroupBarrier();
                if (lid < s) {
                    let ai = offR * (2u * lid + 1u) - 1u;
                    let bi = offR * (2u * lid + 2u) - 1u;
                    let tmp = wgS3Scan[ai];
                    wgS3Scan[ai] = wgS3Scan[bi];
                    wgS3Scan[bi] = wgS3Scan[bi] + tmp;
                }
            }
            workgroupBarrier();
            if (inR && myDig == dg) { myLocalRank = wgS3Scan[lid]; }
            workgroupBarrier();
        }
        if (lid == 0u) {
            var run: u32 = 0u;
            for (var dg: u32 = 0u; dg < 16u; dg += 1u) {
                wgS3DigOff[dg] = run;
                run += wgS3DigCnt[dg];
            }
        }
        workgroupBarrier();
        if (inR) {
            let dst = wgS3DigOff[myDig] + myLocalRank;
            if (useA) { s3CSR.keysB[dst] = myKey; } else { s3CSR.keysA[dst] = myKey; }
        }
        storageBarrier();
    }

    // Step 4: Adjacent-difference CSR boundary extraction (after 4 passes, result is in keysA)
    if (lid < numE) {
        let k   = s3CSR.keysA[lid];
        let bId = k >> 16u;
        s3CSR.csrManifolds[lid] = k & 0xFFFFu;
        if (lid == 0u || (s3CSR.keysA[lid - 1u] >> 16u) != bId) {
            s3CSR.incStart[bId] = lid;
        }
        if (lid + 1u == numE || (s3CSR.keysA[lid + 1u] >> 16u) != bId) {
            s3CSR.incEnd[bId] = lid + 1u;
        }
    }
}

// ===========================================================================
// Stage 4: Zero-Atomic Deterministic Bipartite MIS + mex Parallel Coloring
//          (@ADD.ColorNoRace, @GPH.ColorFactor, @GPU.PermMISColor)
// Workgroup shared memory: ONLY wgFlag[256] == 1,024 B (atomic 0)
// ===========================================================================
@group(0) @binding(0) var<storage, read> s4Bodies: BodySoA;
@group(0) @binding(1) var<storage, read> s4Mfs: ManifoldBuf;
@group(0) @binding(2) var<storage, read> s4CSR: CSRBuf;
@group(0) @binding(3) var<storage, read_write> s4Buckets: ColorBucketsBuf;

var<workgroup> wgFlag: array<u32, 256>; // 1,024 B tree-reduction OR

@compute @workgroup_size(256, 1, 1)
fn stage4_color_bipartite_mis(@builtin(local_invocation_index) lid: u32) {
    let nB  = min(s4Bodies.metaU.x, MAX_BODIES);
    let nMf = min(s4Mfs.header.x, MAX_MANIFOLDS);

    if (lid < MAX_MANIFOLDS) {
        s4Buckets.mfColor[lid] = UNCOLORED;
    }
    if (lid < 32u) {
        s4Buckets.bestPerBody[lid] = UNCOLORED;
    }
    storageBarrier();

    var roundsRun: u32 = 0u;
    for (var round: u32 = 0u; round < MAX_MANIFOLDS; round += 1u) {
        // Tree-reduction OR to check remaining uncolored manifolds (atomic 0!)
        var myUnc: u32 = 0u;
        for (var m: u32 = lid; m < nMf; m += WORKGROUP_SIZE) {
            if (s4Buckets.mfColor[m] == UNCOLORED) { myUnc = 1u; }
        }
        wgFlag[lid] = myUnc;
        for (var stride: u32 = 128u; stride > 0u; stride = stride >> 1u) {
            workgroupBarrier();
            if (lid < stride) { wgFlag[lid] = wgFlag[lid] | wgFlag[lid + stride]; }
        }
        let anyUnc = workgroupUniformLoad(&wgFlag[0]);
        if (anyUnc == 0u) { break; }
        roundsRun = round + 1u;

        // Pass A: Each dynamic body selects max perm32(pairKey) uncolored incident manifold
        for (var b: u32 = lid; b < nB; b += WORKGROUP_SIZE) {
            let isDyn = u32(s4Bodies.aabbMax[b].w + 0.5) == 1u;
            var bestM: u32 = UNCOLORED;
            var bestP: u32 = 0u;
            if (isDyn) {
                let st = s4CSR.incStart[b];
                let en = s4CSR.incEnd[b];
                for (var k: u32 = st; k < en; k += 1u) {
                    let m = s4CSR.csrManifolds[k];
                    if (s4Buckets.mfColor[m] == UNCOLORED) {
                        let info = s4Mfs.manifolds[m].infoU;
                        let pr   = perm32(pack_pair_key(info.x, info.y));
                        if (bestM == UNCOLORED || pr > bestP || (pr == bestP && m > bestM)) {
                            bestM = m;
                            bestP = pr;
                        }
                    }
                }
            }
            s4Buckets.bestPerBody[b] = bestM;
        }
        storageBarrier();

        // Pass B: Winners m in I_r agree at all dynamic endpoints -> assign mex(U_m)
        // Uses 64-bit maskLo/maskHi fast path (avoids WGSL u32 shift mod-32 wrap!)
        // plus unbounded c >= 64 linear scan fallback (ZERO implicit truncation!).
        for (var m: u32 = lid; m < nMf; m += WORKGROUP_SIZE) {
            if (s4Buckets.mfColor[m] != UNCOLORED) { continue; }
            let info = s4Mfs.manifolds[m].infoU;
            let a    = info.x;
            let b    = info.y;
            let dynA = (a < nB) && (u32(s4Bodies.aabbMax[a].w + 0.5) == 1u);
            let dynB = (b < nB) && (u32(s4Bodies.aabbMax[b].w + 0.5) == 1u);
            let winA = (!dynA) || (s4Buckets.bestPerBody[a] == m);
            let winB = (!dynB) || (s4Buckets.bestPerBody[b] == m);
            if (winA && winB) {
                var maskLo: u32 = 0u;
                var maskHi: u32 = 0u;
                if (dynA) {
                    let st = s4CSR.incStart[a]; let en = s4CSR.incEnd[a];
                    for (var k: u32 = st; k < en; k += 1u) {
                        let nb = s4CSR.csrManifolds[k];
                        if (nb == m) { continue; }
                        let c = s4Buckets.mfColor[nb];
                        if (c < 32u) { maskLo |= (1u << c); }
                        else if (c < 64u) { maskHi |= (1u << (c - 32u)); }
                    }
                }
                if (dynB) {
                    let st = s4CSR.incStart[b]; let en = s4CSR.incEnd[b];
                    for (var k: u32 = st; k < en; k += 1u) {
                        let nb = s4CSR.csrManifolds[k];
                        if (nb == m) { continue; }
                        let c = s4Buckets.mfColor[nb];
                        if (c < 32u) { maskLo |= (1u << c); }
                        else if (c < 64u) { maskHi |= (1u << (c - 32u)); }
                    }
                }
                var chosen: u32 = 64u;
                if (maskLo != 0xFFFFFFFFu) {
                    chosen = countTrailingZeros(~maskLo);
                } else if (maskHi != 0xFFFFFFFFu) {
                    chosen = 32u + countTrailingZeros(~maskHi);
                } else {
                    // Unbounded >= 64 linear scan fallback (zero implicit truncation)
                    for (var candC: u32 = 64u; candC < MAX_MANIFOLDS + 1u; candC += 1u) {
                        var taken = false;
                        if (dynA) {
                            for (var k: u32 = s4CSR.incStart[a]; k < s4CSR.incEnd[a]; k += 1u) {
                                let nb = s4CSR.csrManifolds[k];
                                if (nb != m && s4Buckets.mfColor[nb] == candC) { taken = true; break; }
                            }
                        }
                        if (!taken && dynB) {
                            for (var k: u32 = s4CSR.incStart[b]; k < s4CSR.incEnd[b]; k += 1u) {
                                let nb = s4CSR.csrManifolds[k];
                                if (nb != m && s4Buckets.mfColor[nb] == candC) { taken = true; break; }
                            }
                        }
                        if (!taken) { chosen = candC; break; }
                    }
                }
                s4Buckets.mfColor[m] = chosen;
            }
        }
        storageBarrier();
    }

    // Live @ADD.ColorNoRace verification & point-unit comparison telemetry (lid == 0)
    if (lid == 0u) {
        var numCols: u32 = 0u;
        var maxDeg:  u32 = 0u;
        var maxPtC:  u32 = 0u;
        var conflicts: u32 = 0u;
        for (var m: u32 = 0u; m < nMf; m += 1u) {
            let cm = s4Buckets.mfColor[m];
            if (cm != UNCOLORED) { numCols = max(numCols, cm + 1u); }
            let infoM = s4Mfs.manifolds[m].infoU;
            var deg: u32 = 0u;
            for (var m2: u32 = 0u; m2 < nMf; m2 += 1u) {
                if (m2 == m) { continue; }
                let info2 = s4Mfs.manifolds[m2].infoU;
                let a1 = infoM.x; let b1 = infoM.y;
                let a2 = info2.x; let b2 = info2.y;
                let dA1 = (a1 < nB) && (u32(s4Bodies.aabbMax[a1].w + 0.5) == 1u);
                let dB1 = (b1 < nB) && (u32(s4Bodies.aabbMax[b1].w + 0.5) == 1u);
                let shareA = dA1 && (a1 == a2 || a1 == b2);
                let shareB = dB1 && (b1 == a2 || b1 == b2);
                if (shareA || shareB) {
                    deg += 1u;
                    if (m2 > m && s4Buckets.mfColor[m2] == cm) {
                        conflicts += 1u;
                    }
                }
            }
            maxDeg = max(maxDeg, deg);
        }
        // Lower bound / clique size for point-unit coloring: max dynamic body incident contact points
        for (var b: u32 = 0u; b < nB; b += 1u) {
            if (u32(s4Bodies.aabbMax[b].w + 0.5) != 1u) { continue; }
            var ptsAtB: u32 = 0u;
            for (var k: u32 = s4CSR.incStart[b]; k < s4CSR.incEnd[b]; k += 1u) {
                ptsAtB += s4Mfs.manifolds[s4CSR.csrManifolds[k]].infoU.z;
            }
            maxPtC = max(maxPtC, ptsAtB);
        }
        // Point-unit parallel First-Fit needs at least max clique maxPtC (and typically maxPtC + 1)
        let ptColEst = select(0u, maxPtC + select(0u, 1u, nMf > 1u), nMf > 0u);
        s4Buckets.header0 = vec4<u32>(numCols, nMf, roundsRun, maxDeg);
        s4Buckets.header1 = vec4<u32>(conflicts, ptColEst, 2u * ptColEst + 2u, 1u);
    }
}

// ===========================================================================
// Stage 5: Zero-Atomic 4-Pass Radix-Sort Color Bucketing (@GPH.ColorBuckets)
//          Zero implicit truncation (colors >= MAX_COLOR_CAP route to slot 64)
// ===========================================================================
@group(0) @binding(0) var<storage, read> s5Mfs: ManifoldBuf;
@group(0) @binding(1) var<storage, read_write> s5Buckets: ColorBucketsBuf;

var<workgroup> wgS5Scan:   array<u32, 256>; // 1,024 B
var<workgroup> wgS5DigCnt: array<u32, 16>;  // 64 B
var<workgroup> wgS5DigOff: array<u32, 16>;  // 64 B

@compute @workgroup_size(256, 1, 1)
fn stage5_bucket_color_radix(@builtin(local_invocation_index) lid: u32) {
    let nMf = min(s5Mfs.header.x, MAX_MANIFOLDS);
    if (lid < nMf) {
        let cClamped = min(s5Buckets.mfColor[lid], MAX_COLOR_CAP);
        s5Buckets.keysA[lid] = (cClamped << 16u) | (lid & 0xFFFFu);
    }
    if (lid < 68u) {
        s5Buckets.colorStart[lid] = 0u;
        s5Buckets.colorEnd[lid]   = 0u;
    }
    storageBarrier();

    // 4-bit x 4-pass zero-atomic stable radix sort on upper 16 bits (color index)
    for (var passIdx: u32 = 0u; passIdx < 4u; passIdx += 1u) {
        let shift = 16u + 4u * passIdx;
        let useA  = (passIdx & 1u) == 0u;
        let inR   = lid < nMf;
        var myKey: u32 = 0u;
        var myDig: u32 = 99u;
        if (inR) {
            myKey = select(s5Buckets.keysB[lid], s5Buckets.keysA[lid], useA);
            myDig = (myKey >> shift) & 0xFu;
        }
        var myLocalRank: u32 = 0u;
        for (var dg: u32 = 0u; dg < 16u; dg += 1u) {
            wgS5Scan[lid] = select(0u, 1u, inR && myDig == dg);
            var offR: u32 = 1u;
            for (var s: u32 = 128u; s > 0u; s = s >> 1u) {
                workgroupBarrier();
                if (lid < s) {
                    let ai = offR * (2u * lid + 1u) - 1u;
                    let bi = offR * (2u * lid + 2u) - 1u;
                    wgS5Scan[bi] = wgS5Scan[bi] + wgS5Scan[ai];
                }
                offR = offR << 1u;
            }
            workgroupBarrier();
            if (lid == 0u) {
                wgS5DigCnt[dg] = wgS5Scan[255u];
                wgS5Scan[255u] = 0u;
            }
            for (var s: u32 = 1u; s < 256u; s = s << 1u) {
                offR = offR >> 1u;
                workgroupBarrier();
                if (lid < s) {
                    let ai = offR * (2u * lid + 1u) - 1u;
                    let bi = offR * (2u * lid + 2u) - 1u;
                    let tmp = wgS5Scan[ai];
                    wgS5Scan[ai] = wgS5Scan[bi];
                    wgS5Scan[bi] = wgS5Scan[bi] + tmp;
                }
            }
            workgroupBarrier();
            if (inR && myDig == dg) { myLocalRank = wgS5Scan[lid]; }
            workgroupBarrier();
        }
        if (lid == 0u) {
            var run: u32 = 0u;
            for (var dg: u32 = 0u; dg < 16u; dg += 1u) {
                wgS5DigOff[dg] = run;
                run += wgS5DigCnt[dg];
            }
        }
        workgroupBarrier();
        if (inR) {
            let dst = wgS5DigOff[myDig] + myLocalRank;
            if (useA) { s5Buckets.keysB[dst] = myKey; } else { s5Buckets.keysA[dst] = myKey; }
        }
        storageBarrier();
    }

    // Adjacent-difference color range extraction (result resides in keysA)
    if (lid < nMf) {
        let k = s5Buckets.keysA[lid];
        let c = k >> 16u;
        s5Buckets.orderedManifolds[lid] = k & 0xFFFFu;
        if (lid == 0u || (s5Buckets.keysA[lid - 1u] >> 16u) != c) {
            s5Buckets.colorStart[c] = lid;
        }
        if (lid + 1u == nMf || (s5Buckets.keysA[lid + 1u] >> 16u) != c) {
            s5Buckets.colorEnd[c] = lid + 1u;
        }
    }
    storageBarrier();
    if (lid == 0u) {
        var totBucketed: u32 = 0u;
        let parLim = min(s5Buckets.header0.x, MAX_COLOR_CAP);
        for (var c: u32 = 0u; c < parLim; c += 1u) {
            totBucketed += (s5Buckets.colorEnd[c] - s5Buckets.colorStart[c]);
        }
        // Include overflow bucket 64 in zero-drop accounting
        totBucketed += (s5Buckets.colorEnd[MAX_COLOR_CAP] - s5Buckets.colorStart[MAX_COLOR_CAP]);
        s5Buckets.header1.w = select(0u, 1u, totBucketed == nMf);
    }
}

// ===========================================================================
// Stage 6 (Primary): Single-Workgroup 4-Phase Parallel Physics Kernel
//                    (@GPH.FourPhaseDef, @GPH.UniformBarrier, @GPH.StepInvariants)
//
// SHARED MEMORY: STRICTLY 4 BYTES (wgNumColors) — workgroupUniformLoad
// BARRIERS:      STANDALONE storageBarrier() OUTSIDE ALL STRIDE LOOPS
// ===========================================================================
@group(0) @binding(0) var<uniform> s6Params: FrameParams;
@group(0) @binding(1) var<storage, read_write> s6Bodies: BodySoA;
@group(0) @binding(2) var<storage, read_write> s6Mfs: ManifoldBuf;
@group(0) @binding(3) var<storage, read> s6Buckets: ColorBucketsBuf;

var<workgroup> wgNumColors: u32; // STRICTLY 4 BYTES!

fn s6_predict_body(b: u32, dt: f32, gravG: f32) {
    let m0   = s6Bodies.m[b];
    let w0   = s6Bodies.bE[b].xyz;
    let v0   = s6Bodies.bI[b].xyz;
    let role = u32(s6Bodies.aabbMax[b].w + 0.5);
    // Save MotorPrev for ALL bodies (including kinematic bodies)
    s6Bodies.mPrev[b] = m0;
    if (role == 1u) {
        let vwNow  = unit_motor_apply_dir(m0, v0);
        let vwPred = vwNow + vec3<f32>(0.0, -gravG * dt, 0.0);
        let tTr    = make_translator(vwPred * dt);
        let cOut   = catto_gyro_omega(s6Bodies.iner[b], dt, vec3<f32>(0.0), w0);
        let wPred  = cOut.xyz;
        let uRot   = cayley_step(Bivector(wPred * dt, vec3<f32>(0.0)));
        let mPred  = motor_mul(tTr, motor_mul(m0, uRot));
        let vBody  = unit_motor_apply_dir(motor_rev(mPred), vwPred);
        s6Bodies.m[b]     = mPred;
        s6Bodies.bE[b]    = vec4<f32>(wPred, 1.0);
        s6Bodies.bI[b]    = vec4<f32>(vBody, 0.0);
        s6Bodies.bPreE[b] = vec4<f32>(wPred, 0.0);
        s6Bodies.bPreI[b] = vec4<f32>(vBody, 0.0);
    } else if (role == 2u) {
        // Kinematic body: advance by prescribed Twist & save TwistPre for Phase-4 v_n^{pre}
        let mNext = motor_mul(m0, cayley_step(Bivector(w0 * dt, v0 * dt)));
        s6Bodies.m[b]     = mNext;
        s6Bodies.bPreE[b] = vec4<f32>(w0, 0.0);
        s6Bodies.bPreI[b] = vec4<f32>(v0, 0.0);
    } else {
        s6Bodies.bPreE[b] = vec4<f32>(0.0);
        s6Bodies.bPreI[b] = vec4<f32>(0.0);
    }
}

fn s6_reset_manifold(mi: u32, nB: u32) {
    let info = s6Mfs.manifolds[mi].infoU;
    let iA   = info.x;
    let iB   = info.y;
    let nPts = min(info.z, 4u);
    let mA   = s6Bodies.m[iA];
    let bA   = Bivector(s6Bodies.bPreE[iA].xyz, s6Bodies.bPreI[iA].xyz);
    var mB   = id_motor();
    var bB   = zero_biv();
    if (iB < nB) {
        mB = s6Bodies.m[iB];
        bB = Bivector(s6Bodies.bPreE[iB].xyz, s6Bodies.bPreI[iB].xyz);
    }
    let nW = unit_motor_apply_dir(mB, s6Mfs.manifolds[mi].planeB.xyz);
    s6Mfs.manifolds[mi].normW = vec4<f32>(nW, 0.0);
    for (var k: u32 = 0u; k < nPts; k += 1u) {
        let rA  = s6Mfs.manifolds[mi].pts[k].rA.xyz;
        let pAw = unit_motor_apply_point(mA, rA);
        let lW  = make_ray_line(pAw, nW);
        let lA  = unit_motor_pullback_line(mA, lW);
        let lB  = unit_motor_pullback_line(mB, lW);
        let vnP = dual_pairing(bA, lA) - dual_pairing(bB, lB);
        s6Mfs.manifolds[mi].pts[k].rA.w = 0.0;
        s6Mfs.manifolds[mi].pts[k].aux  = vec4<f32>(vnP, 0.0, 0.0, 0.0);
    }
}

// Single-thread manifold-unit position operator PosStep_m (@GPH.ColorStepDef(1))
// Loads (M_A, M_B) ONCE, solves 1..4 pts in registers (tangent-space Delassus
// symmetric PGS + exclusive 2D-disk static friction), applies ONE exact Cayley step.
fn solve_manifold_position_xpbd(mi: u32, nB: u32, alphaT: f32, muS: f32) {
    let info  = s6Mfs.manifolds[mi].infoU;
    let iA    = info.x;
    let iB    = info.y;
    let nPts  = min(info.z, 4u);
    let dynB  = (iB < nB) && (u32(s6Bodies.aabbMax[iB].w + 0.5) == 1u);
    let hasB  = iB < nB;
    let piB   = s6Mfs.manifolds[mi].planeB;
    let nBVec = piB.xyz;
    let invA  = s6Bodies.invIner[iA];
    var invB  = vec4<f32>(0.0);
    var mB    = id_motor();
    var mBPrev = id_motor();
    if (hasB) {
        mB     = s6Bodies.m[iB];
        mBPrev = s6Bodies.mPrev[iB];
        if (dynB) { invB = s6Bodies.invIner[iB]; }
    }
    var mA     = s6Bodies.m[iA];
    let mAPrev = s6Bodies.mPrev[iA];
    let mBRev  = motor_rev(mB);
    let nW0    = unit_motor_apply_dir(mB, nBVec);
    let tRef   = select(vec3<f32>(1.0, 0.0, 0.0), vec3<f32>(0.0, 1.0, 0.0), abs(nW0.y) < 0.9);
    let t1W    = normalize(cross(tRef, nW0));
    let t2W    = cross(nW0, t1W);

    var rAs: array<vec3<f32>, 4>;
    var g0s: array<f32, 4>;
    var lnAs: array<Bivector, 4>; var lnBs: array<Bivector, 4>;
    var vnAs: array<Bivector, 4>; var vnBs: array<Bivector, 4>;
    var wNAs: array<f32, 4>;      var wNBs: array<f32, 4>;
    var lt1As: array<Bivector, 4>; var lt1Bs: array<Bivector, 4>;
    var vt1As: array<Bivector, 4>; var vt1Bs: array<Bivector, 4>;
    var wT1s: array<f32, 4>;
    var lt2As: array<Bivector, 4>; var lt2Bs: array<Bivector, 4>;
    var vt2As: array<Bivector, 4>; var vt2Bs: array<Bivector, 4>;
    var wT2s: array<f32, 4>;
    var s10s: array<f32, 4>; var s20s: array<f32, 4>;
    var lamNs: array<f32, 4> = array<f32, 4>(0.0, 0.0, 0.0, 0.0);
    var lamT2: array<vec2<f32>, 4>;
    var penMf: f32 = 0.0;

    for (var k: u32 = 0u; k < nPts; k += 1u) {
        let rA   = s6Mfs.manifolds[mi].pts[k].rA.xyz;
        rAs[k]   = rA;
        lamT2[k] = vec2<f32>(0.0, 0.0);
        let pAw  = unit_motor_apply_point(mA, rA);
        let g0   = speculative_gap(mA, mB, piB, rA);
        g0s[k]   = g0;
        penMf    = max(penMf, max(0.0, -g0));
        let pAPrev = unit_motor_apply_point(mAPrev, rA);
        let rBCur  = unit_motor_apply_point(mBRev, pAw);
        let pBPrev = unit_motor_apply_point(mBPrev, rBCur);
        let dp0    = pBPrev - pAPrev;
        s10s[k]    = dot(dp0, t1W);
        s20s[k]    = dot(dp0, t2W);

        let lW  = make_ray_line(pAw, nW0);
        let lA  = unit_motor_pullback_line(mA, lW);
        let lB  = unit_motor_pullback_line(mB, lW);
        lnAs[k] = lA; lnBs[k] = lB;
        vnAs[k] = apply_inv_inertia_inv(invA, lA);
        vnBs[k] = apply_inv_inertia_inv(invB, lB);
        wNAs[k] = dual_pairing(vnAs[k], lA);
        wNBs[k] = dual_pairing(vnBs[k], lB);

        let lt1W = make_ray_line(pAw, t1W);
        let lt1A = unit_motor_pullback_line(mA, lt1W);
        let lt1B = unit_motor_pullback_line(mB, lt1W);
        lt1As[k] = lt1A; lt1Bs[k] = lt1B;
        vt1As[k] = apply_inv_inertia_inv(invA, lt1A);
        vt1Bs[k] = apply_inv_inertia_inv(invB, lt1B);
        wT1s[k]  = max(dual_pairing(vt1As[k], lt1A) + dual_pairing(vt1Bs[k], lt1B), 1e-8);

        let lt2W = make_ray_line(pAw, t2W);
        let lt2A = unit_motor_pullback_line(mA, lt2W);
        let lt2B = unit_motor_pullback_line(mB, lt2W);
        lt2As[k] = lt2A; lt2Bs[k] = lt2B;
        vt2As[k] = apply_inv_inertia_inv(invA, lt2A);
        vt2Bs[k] = apply_inv_inertia_inv(invB, lt2B);
        wT2s[k]  = max(dual_pairing(vt2As[k], lt2A) + dual_pairing(vt2Bs[k], lt2B), 1e-8);
    }

    let microN = select(12u, 1u, nPts <= 1u);
    var dBA = zero_biv();
    var dBB = zero_biv();

    // 2a. Normal Delassus symmetric PGS strictly within {A, B}
    for (var it: u32 = 0u; it < microN; it += 1u) {
        let rev = (it & 1u) == 1u;
        for (var kk: u32 = 0u; kk < nPts; kk += 1u) {
            let k    = select(kk, (nPts - 1u) - kk, rev);
            let g    = g0s[k] + dual_pairing(dBA, lnAs[k]) - dual_pairing(dBB, lnBs[k]);
            let xRes = xpbd_normal_delta(g, lamNs[k], wNAs[k], wNBs[k], alphaT);
            lamNs[k] = xRes.x;
            let dLam = xRes.y;
            if (dLam != 0.0) {
                dBA = biv_add(dBA, biv_scale( dLam, vnAs[k]));
                if (dynB) { dBB = biv_add(dBB, biv_scale(-dLam, vnBs[k])); }
            }
        }
    }

    let dBANorm   = dBA;
    let dBBNorm   = dBB;
    var lamNsNorm = lamNs;
    var sumLamN: f32     = 0.0;
    var maxInitSlip: f32 = 0.0;
    for (var k: u32 = 0u; k < nPts; k += 1u) {
        sumLamN += lamNs[k];
        if (lamNs[k] > 0.0) {
            let s1 = s10s[k] + dual_pairing(dBA, lt1As[k]) - dual_pairing(dBB, lt1Bs[k]);
            let s2 = s20s[k] + dual_pairing(dBA, lt2As[k]) - dual_pairing(dBB, lt2Bs[k]);
            maxInitSlip = max(maxInitSlip, sqrt(s1 * s1 + s2 * s2));
        }
    }

    // 2b. Exclusive coupled 2D-disk static friction + normal rebalance (@PHY.TwoStageFricDef(1))
    var isStkMf: bool = false;
    if (sumLamN > 0.0) {
        for (var it: u32 = 0u; it < microN; it += 1u) {
            let rev = (it & 1u) == 1u;
            for (var kk: u32 = 0u; kk < nPts; kk += 1u) {
                let k    = select(kk, (nPts - 1u) - kk, rev);
                let lOld = lamT2[k];
                var lNew = vec2<f32>(0.0, 0.0);
                if (lamNs[k] > 0.0) {
                    let s1   = s10s[k] + dual_pairing(dBA, lt1As[k]) - dual_pairing(dBB, lt1Bs[k]);
                    let s2   = s20s[k] + dual_pairing(dBA, lt2As[k]) - dual_pairing(dBB, lt2Bs[k]);
                    let lTry = lOld + vec2<f32>(s1 / wT1s[k], s2 / wT2s[k]);
                    let lLim = (1.02 * muS) * lamNs[k];
                    let n2   = dot(lTry, lTry);
                    lNew     = lTry;
                    if (n2 > lLim * lLim && n2 > 1e-18) {
                        lNew = lTry * (lLim / sqrt(n2));
                    }
                }
                let dL   = lNew - lOld;
                lamT2[k] = lNew;
                if (dL.x != 0.0) {
                    dBA = biv_add(dBA, biv_scale(-dL.x, vt1As[k]));
                    if (dynB) { dBB = biv_add(dBB, biv_scale( dL.x, vt1Bs[k])); }
                }
                if (dL.y != 0.0) {
                    dBA = biv_add(dBA, biv_scale(-dL.y, vt2As[k]));
                    if (dynB) { dBB = biv_add(dBB, biv_scale( dL.y, vt2Bs[k])); }
                }
            }
            for (var kk: u32 = 0u; kk < nPts; kk += 1u) {
                let k    = select(kk, (nPts - 1u) - kk, rev);
                let g    = g0s[k] + dual_pairing(dBA, lnAs[k]) - dual_pairing(dBB, lnBs[k]);
                let xRes = xpbd_normal_delta(g, lamNs[k], wNAs[k], wNBs[k], alphaT);
                lamNs[k] = xRes.x;
                let dLam = xRes.y;
                if (dLam != 0.0) {
                    dBA = biv_add(dBA, biv_scale( dLam, vnAs[k]));
                    if (dynB) { dBB = biv_add(dBB, biv_scale(-dLam, vnBs[k])); }
                }
            }
        }
        var maxRemSlip: f32 = 0.0;
        var sumLamNTry: f32 = 0.0;
        var sumLamT2        = vec2<f32>(0.0, 0.0);
        for (var k: u32 = 0u; k < nPts; k += 1u) {
            if (lamNs[k] <= 0.0) { continue; }
            sumLamNTry += lamNs[k];
            sumLamT2   += lamT2[k];
            let s1 = s10s[k] + dual_pairing(dBA, lt1As[k]) - dual_pairing(dBB, lt1Bs[k]);
            let s2 = s20s[k] + dual_pairing(dBA, lt2As[k]) - dual_pairing(dBB, lt2Bs[k]);
            maxRemSlip = max(maxRemSlip, sqrt(s1 * s1 + s2 * s2));
        }
        let sumLamTNorm = sqrt(max(0.0, dot(sumLamT2, sumLamT2)));
        let withinCone  = (sumLamTNorm <= muS * sumLamNTry * 1.002) || (maxInitSlip <= SLIP_EPS);
        let stickTol    = max(2.5e-6, 0.06 * maxInitSlip);
        isStkMf         = (maxRemSlip <= stickTol) && withinCone;
        if (!isStkMf) {
            dBA   = dBANorm;
            dBB   = dBBNorm;
            lamNs = lamNsNorm;
            for (var k: u32 = 0u; k < nPts; k += 1u) { lamT2[k] = vec2<f32>(0.0, 0.0); }
        }
    }

    // Apply single exact Rational Cayley pose update (@PHY.XPBDUpdate(2)) & write ONCE
    mA = motor_mul(mA, cayley_step(dBA));
    s6Bodies.m[iA] = mA;
    if (dynB) {
        mB = motor_mul(mB, cayley_step(dBB));
        s6Bodies.m[iB] = mB;
    }
    s6Mfs.manifolds[mi].normW = vec4<f32>(unit_motor_apply_dir(mB, nBVec), max(s6Mfs.manifolds[mi].normW.w, penMf));
    for (var k: u32 = 0u; k < nPts; k += 1u) {
        let rA    = rAs[k];
        let pAEnd = unit_motor_apply_point(mA, rA);
        let gEnd  = speculative_gap(mA, mB, piB, rA);
        let lamT  = sqrt(max(0.0, dot(lamT2[k], lamT2[k])));
        let isStk = select(0.0, 1.0, isStkMf && lamNs[k] > 0.0);
        s6Mfs.manifolds[mi].pts[k].rA.w  = lamNs[k];
        s6Mfs.manifolds[mi].pts[k].wPos  = vec4<f32>(pAEnd, gEnd);
        s6Mfs.manifolds[mi].pts[k].aux.y = lamT;
        s6Mfs.manifolds[mi].pts[k].aux.z = isStk;
    }
}

// Phase 3: Measure pre-cleanup Study norm error, apply @NSA.UnlockSpin & @LIE.VelRecovery
fn study_cleanup_and_log_vel_recovery(b: u32, dt: f32) {
    let role = u32(s6Bodies.aabbMax[b].w + 0.5);
    if (role != 1u) { return; } // B_stat (static/kinematic) untouched!
    let mCur  = s6Bodies.m[b];
    let sn    = study_norm(mCur);
    let uErr  = abs(sn.x - 1.0) + abs(sn.y);
    s6Bodies.bPreE[b].w = max(s6Bodies.bPreE[b].w, uErr);
    let mClean = spin_normalize(mCur);
    let bRec   = vel_recovery(dt, s6Bodies.mPrev[b], mClean);
    s6Bodies.m[b]  = mClean;
    s6Bodies.bE[b] = vec4<f32>(bRec.e, 1.0);
    s6Bodies.bI[b] = vec4<f32>(bRec.i, 0.0);
}

// Single-thread manifold-unit velocity dissipation VelStep_m (@GPH.ColorStepDef(2))
fn solve_manifold_velocity_dissip(mi: u32, nB: u32, dt: f32, restE: f32, muK: f32, muS: f32, gravG: f32) {
    let info  = s6Mfs.manifolds[mi].infoU;
    let iA    = info.x;
    let iB    = info.y;
    let nPts  = min(info.z, 4u);
    let hasB  = iB < nB;
    let dynB  = hasB && (u32(s6Bodies.aabbMax[iB].w + 0.5) == 1u);
    let mA    = s6Bodies.m[iA];
    let invA  = s6Bodies.invIner[iA];
    var mB    = id_motor();
    var invB  = vec4<f32>(0.0);
    var bB    = zero_biv();
    if (hasB) {
        mB = s6Bodies.m[iB];
        bB = Bivector(s6Bodies.bE[iB].xyz, s6Bodies.bI[iB].xyz);
        if (dynB) { invB = s6Bodies.invIner[iB]; }
    }
    var bA = Bivector(s6Bodies.bE[iA].xyz, s6Bodies.bI[iA].xyz);
    let nW = unit_motor_apply_dir(mB, s6Mfs.manifolds[mi].planeB.xyz);
    var minJR: f32 = 0.0;

    // Stage 1: Gated one-sided non-negative restitution (@PHY.Inelastic)
    let restThr = 2.0 * gravG * dt;
    if (nPts <= 1u) {
        for (var k: u32 = 0u; k < nPts; k += 1u) {
            let lamN = s6Mfs.manifolds[mi].pts[k].rA.w;
            if (lamN <= 0.0) { continue; }
            let rA    = s6Mfs.manifolds[mi].pts[k].rA.xyz;
            let vnPre = s6Mfs.manifolds[mi].pts[k].aux.x;
            let pAw   = unit_motor_apply_point(mA, rA);
            let lW    = make_ray_line(pAw, nW);
            let lA    = unit_motor_pullback_line(mA, lW);
            let lB    = unit_motor_pullback_line(mB, lW);
            let wA    = effective_inv_mass_inv(invA, lA);
            let wB    = effective_inv_mass_inv(invB, lB);
            let vn    = dual_pairing(bA, lA) - dual_pairing(bB, lB);
            let jR    = one_sided_restitution_j(lamN, vnPre, vn, restE, gravG, dt, wA, wB);
            minJR = min(minJR, jR);
            if (jR > 0.0) {
                bA = biv_add(bA, biv_scale( jR, apply_inv_inertia_inv(invA, lA)));
                if (dynB) { bB = biv_add(bB, biv_scale(-jR, apply_inv_inertia_inv(invB, lB))); }
            }
        }
    } else {
        var jAcc: array<f32, 4> = array<f32, 4>(0.0, 0.0, 0.0, 0.0);
        for (var vIt: u32 = 0u; vIt < 8u; vIt += 1u) {
            for (var k: u32 = 0u; k < nPts; k += 1u) {
                let lamN = s6Mfs.manifolds[mi].pts[k].rA.w;
                if (lamN <= 0.0) { continue; }
                let rA    = s6Mfs.manifolds[mi].pts[k].rA.xyz;
                let vnPre = s6Mfs.manifolds[mi].pts[k].aux.x;
                let pAw   = unit_motor_apply_point(mA, rA);
                let lW    = make_ray_line(pAw, nW);
                let lA    = unit_motor_pullback_line(mA, lW);
                let lB    = unit_motor_pullback_line(mB, lW);
                let wA    = effective_inv_mass_inv(invA, lA);
                let wB    = effective_inv_mass_inv(invB, lB);
                let vn    = dual_pairing(bA, lA) - dual_pairing(bB, lB);
                let eEff  = select(restE, 0.0, abs(vnPre) <= restThr);
                let vTarg = max(0.0, -eEff * vnPre);
                let rOut  = xpbd_normal_delta(vn - vTarg, jAcc[k], wA, wB, 0.0);
                jAcc[k]   = rOut.x;
                let dJ    = rOut.y;
                if (dJ != 0.0) {
                    bA = biv_add(bA, biv_scale( dJ, apply_inv_inertia_inv(invA, lA)));
                    if (dynB) { bB = biv_add(bB, biv_scale(-dJ, apply_inv_inertia_inv(invB, lB))); }
                }
            }
        }
        for (var k: u32 = 0u; k < nPts; k += 1u) { minJR = min(minJR, jAcc[k]); }
    }

    // Stage 2: Resting sticking jitter cleanup + exclusive sliding dynamic friction
    var allStickRest = true;
    var anyAct = false;
    for (var k: u32 = 0u; k < nPts; k += 1u) {
        let lamN  = s6Mfs.manifolds[mi].pts[k].rA.w;
        let isStk = s6Mfs.manifolds[mi].pts[k].aux.z > 0.5;
        let vnPre = s6Mfs.manifolds[mi].pts[k].aux.x;
        if (lamN > 0.0) {
            anyAct = true;
            if (!isStk || abs(vnPre) > restThr) { allStickRest = false; }
        }
    }
    if (anyAct && allStickRest) {
        for (var sIt: u32 = 0u; sIt < 4u; sIt += 1u) {
            for (var k: u32 = 0u; k < nPts; k += 1u) {
                let lamN = s6Mfs.manifolds[mi].pts[k].rA.w;
                if (lamN <= 0.0) { continue; }
                let rA  = s6Mfs.manifolds[mi].pts[k].rA.xyz;
                let pAw = unit_motor_apply_point(mA, rA);
                let lW  = make_ray_line(pAw, nW);
                let lA  = unit_motor_pullback_line(mA, lW);
                let lB  = unit_motor_pullback_line(mB, lW);
                let wN  = effective_inv_mass_inv(invA, lA) + effective_inv_mass_inv(invB, lB);
                let vnC = dual_pairing(bA, lA) - dual_pairing(bB, lB);
                if (abs(vnC) < 5e-3 && wN > 1e-8) {
                    let jN = -vnC / wN;
                    bA = biv_add(bA, biv_scale( jN, apply_inv_inertia_inv(invA, lA)));
                    if (dynB) { bB = biv_add(bB, biv_scale(-jN, apply_inv_inertia_inv(invB, lB))); }
                }
                let rBCur = unit_motor_apply_point(motor_rev(mB), pAw);
                let vPA   = point_vel_world(mA, bA, rA);
                let vPB   = select(vec3<f32>(0.0), point_vel_world(mB, bB, rBCur), hasB);
                let vRel  = vPA - vPB;
                let vT    = vRel - nW * dot(vRel, nW);
                let vtL2  = dot(vT, vT);
                if (vtL2 > SLIP_EPS * SLIP_EPS) {
                    let vtLen = sqrt(vtL2);
                    let tW    = vT / vtLen;
                    let ltW   = make_ray_line(pAw, tW);
                    let ltA   = unit_motor_pullback_line(mA, ltW);
                    let ltB   = unit_motor_pullback_line(mB, ltW);
                    let wtSum = effective_inv_mass_inv(invA, ltA) + effective_inv_mass_inv(invB, ltB);
                    let jt    = min(muS * (lamN / dt), vtLen / max(wtSum, 1e-8));
                    bA = biv_add(bA, biv_scale(-jt, apply_inv_inertia_inv(invA, ltA)));
                    if (dynB) { bB = biv_add(bB, biv_scale( jt, apply_inv_inertia_inv(invB, ltB))); }
                }
            }
        }
    }
    for (var k: u32 = 0u; k < nPts; k += 1u) {
        let lamN  = s6Mfs.manifolds[mi].pts[k].rA.w;
        let isStk = s6Mfs.manifolds[mi].pts[k].aux.z > 0.5;
        if (lamN <= 0.0 || isStk) { continue; }
        let rA    = s6Mfs.manifolds[mi].pts[k].rA.xyz;
        let pAw   = unit_motor_apply_point(mA, rA);
        let rBCur = unit_motor_apply_point(motor_rev(mB), pAw);
        let vPA   = point_vel_world(mA, bA, rA);
        let vPB   = select(vec3<f32>(0.0), point_vel_world(mB, bB, rBCur), hasB);
        let vRel  = vPA - vPB;
        let vT    = vRel - nW * dot(vRel, nW);
        let vtL2  = dot(vT, vT);
        if (vtL2 > SLIP_EPS * SLIP_EPS) {
            let vtLen  = sqrt(vtL2);
            let tW     = vT / vtLen;
            let ltW    = make_ray_line(pAw, tW);
            let ltA    = unit_motor_pullback_line(mA, ltW);
            let ltB    = unit_motor_pullback_line(mB, ltW);
            let wtSum  = effective_inv_mass_inv(invA, ltA) + effective_inv_mass_inv(invB, ltB);
            let jt     = min(muK * (lamN / dt), vtLen / max(wtSum, 1e-8));
            bA = biv_add(bA, biv_scale(-jt, apply_inv_inertia_inv(invA, ltA)));
            if (dynB) { bB = biv_add(bB, biv_scale( jt, apply_inv_inertia_inv(invB, ltB))); }
        }
    }

    // Write dynamic body Twists back ONCE (static/kinematic B_stat untouched!)
    s6Bodies.bE[iA] = vec4<f32>(bA.e, 1.0);
    s6Bodies.bI[iA] = vec4<f32>(bA.i, 0.0);
    if (dynB) {
        s6Bodies.bE[iB] = vec4<f32>(bB.e, 1.0);
        s6Bodies.bI[iB] = vec4<f32>(bB.i, 0.0);
    }
    s6Mfs.manifolds[mi].pts[0u].aux.w = min(s6Mfs.manifolds[mi].pts[0u].aux.w, minJR);
}

@compute @workgroup_size(256, 1, 1)
fn substep_solver_4phase(@builtin(local_invocation_index) lid: u32) {
    // Promote dynamic numColors to WGSL uniform value using ONLY 4 bytes of shared memory!
    if (lid == 0u) { wgNumColors = min(s6Buckets.header0.x, MAX_COLOR_CAP); }
    let numColors = workgroupUniformLoad(&wgNumColors);

    let isPaused = s6Params.flags0.y > 0.5;
    let doStep   = s6Params.flags0.z > 0.5;
    let nSub     = u32(clamp(s6Params.solverCfg.x + 0.5, 1.0, 16.0));
    let alphaC   = clamp(s6Params.solverCfg.y, 0.0, 0.05);
    let muS      = clamp(s6Params.solverCfg.z, 0.0, 1.5);
    let muK      = clamp(s6Params.solverCfg.w, 0.0, 1.5);
    let restE    = clamp(s6Params.simParams.x, 0.0, 1.0);
    let gravG    = clamp(s6Params.simParams.y, 0.5, 15.0);
    let frameDt  = clamp(s6Params.simParams.z, 0.004, 0.033);
    let dt       = frameDt / f32(nSub);
    let alphaT   = alphaC / (dt * dt);
    let nB       = min(s6Bodies.metaU.x, MAX_BODIES);
    let nMf      = min(s6Mfs.header.x, MAX_MANIFOLDS);

    if (isPaused || !doStep) { return; } // Uniform early exit (uniform params only)

    for (var sub: u32 = 0u; sub < nSub; sub += 1u) {
        // --- Phase 1: Rigid-body prediction (Catto 1-step Newton: RatAlg) + multiplier reset ---
        for (var b: u32 = lid; b < nB; b += WORKGROUP_SIZE) {
            s6_predict_body(b, dt, gravG);
        }
        storageBarrier();
        for (var m: u32 = lid; m < nMf; m += WORKGROUP_SIZE) {
            s6_reset_manifold(m, nB);
        }
        storageBarrier();

        // --- Phase 2: Manifold color-loop position projection (1 thread = 1 manifold, 1..4 pts) ---
        for (var c: u32 = 0u; c < numColors; c += 1u) {
            let cStart = s6Buckets.colorStart[c];
            let cEnd   = s6Buckets.colorEnd[c];
            for (var idx: u32 = cStart + lid; idx < cEnd; idx += WORKGROUP_SIZE) {
                solve_manifold_position_xpbd(s6Buckets.orderedManifolds[idx], nB, alphaT, muS);
            }
            storageBarrier();
        }
        // Zero-truncation overflow bucket (slot 64) processed sequentially by lid == 0
        if (lid == 0u) {
            let oSt = s6Buckets.colorStart[MAX_COLOR_CAP];
            let oEn = s6Buckets.colorEnd[MAX_COLOR_CAP];
            for (var idx: u32 = oSt; idx < oEn; idx += 1u) {
                solve_manifold_position_xpbd(s6Buckets.orderedManifolds[idx], nB, alphaT, muS);
            }
        }
        storageBarrier();

        // --- Phase 3: Study cleanup (RealAlg) & double-cover-guarded log velocity recovery (TransAlg) ---
        for (var b: u32 = lid; b < nB; b += WORKGROUP_SIZE) {
            study_cleanup_and_log_vel_recovery(b, dt);
        }
        storageBarrier();

        // --- Phase 4: Reused color-bucket velocity dissipation (restitution + exclusive friction) ---
        for (var c: u32 = 0u; c < numColors; c += 1u) {
            let cStart = s6Buckets.colorStart[c];
            let cEnd   = s6Buckets.colorEnd[c];
            for (var idx: u32 = cStart + lid; idx < cEnd; idx += WORKGROUP_SIZE) {
                solve_manifold_velocity_dissip(s6Buckets.orderedManifolds[idx], nB, dt, restE, muK, muS, gravG);
            }
            storageBarrier();
        }
        if (lid == 0u) {
            let oSt = s6Buckets.colorStart[MAX_COLOR_CAP];
            let oEn = s6Buckets.colorEnd[MAX_COLOR_CAP];
            for (var idx: u32 = oSt; idx < oEn; idx += 1u) {
                solve_manifold_velocity_dissip(s6Buckets.orderedManifolds[idx], nB, dt, restE, muK, muS, gravG);
            }
        }
        storageBarrier();
    }
}

// ===========================================================================
// Stage 6 (Contrast): Zero-Atomic CSR-Gather Parallel Jacobi Kernel
//                     (@GPH.ColorStepDef(4), @GPH.JacobiContrast)
// Reuses Stage 3 dynamic CSR for 100% atomic-free parallel Gather reduction!
// ===========================================================================
@group(0) @binding(0) var<uniform> s6jParams: FrameParams;
@group(0) @binding(1) var<storage, read_write> s6jBodies: BodySoA;
@group(0) @binding(2) var<storage, read_write> s6jMfs: ManifoldBuf;
@group(0) @binding(3) var<storage, read> s6jCSR: CSRBuf;

var<workgroup> wgJacDiv: array<u32, 256>; // 1,024 B divergence safety guard

@compute @workgroup_size(256, 1, 1)
fn substep_solver_jacobi_csr(@builtin(local_invocation_index) lid: u32) {
    let isPaused = s6jParams.flags0.y > 0.5;
    let doStep   = s6jParams.flags0.z > 0.5;
    let nSub     = u32(clamp(s6jParams.solverCfg.x + 0.5, 1.0, 16.0));
    let alphaC   = clamp(s6jParams.solverCfg.y, 0.0, 0.05);
    let muK      = clamp(s6jParams.solverCfg.w, 0.0, 1.5);
    let restE    = clamp(s6jParams.simParams.x, 0.0, 1.0);
    let gravG    = clamp(s6jParams.simParams.y, 0.5, 15.0);
    let frameDt  = clamp(s6jParams.simParams.z, 0.004, 0.033);
    let omega    = clamp(s6jParams.flags1.w, 0.05, 1.0);
    let dt       = frameDt / f32(nSub);
    let alphaT   = alphaC / (dt * dt);
    let nB       = min(s6jBodies.metaU.x, MAX_BODIES);
    let nMf      = min(s6jMfs.header.x, MAX_MANIFOLDS);

    if (isPaused || !doStep) { return; }

    for (var sub: u32 = 0u; sub < nSub; sub += 1u) {
        // Safety check: stop integrating once unrelaxed Jacobi diverges wildly
        var myDiv: u32 = 0u;
        if (lid < nB && u32(s6jBodies.aabbMax[lid].w + 0.5) == 1u) {
            let pC = unit_motor_apply_point(s6jBodies.m[lid], vec3<f32>(0.0));
            let sn = study_norm(s6jBodies.m[lid]);
            if (!(abs(pC.x) < 22.0 && abs(pC.y) < 22.0 && abs(pC.z) < 22.0) || !(sn.x > 1e-4 && sn.x < 1e4)) {
                myDiv = 1u;
            }
        }
        wgJacDiv[lid] = myDiv;
        for (var s: u32 = 128u; s > 0u; s = s >> 1u) {
            workgroupBarrier();
            if (lid < s) { wgJacDiv[lid] = wgJacDiv[lid] | wgJacDiv[lid + s]; }
        }
        let anyDiv = workgroupUniformLoad(&wgJacDiv[0]);
        if (anyDiv != 0u) { break; }

        // Phase 1: Parallel prediction
        for (var b: u32 = lid; b < nB; b += WORKGROUP_SIZE) {
            let m0   = s6jBodies.m[b];
            let w0   = s6jBodies.bE[b].xyz;
            let v0   = s6jBodies.bI[b].xyz;
            let role = u32(s6jBodies.aabbMax[b].w + 0.5);
            s6jBodies.mPrev[b] = m0;
            if (role == 1u) {
                let vwNow  = unit_motor_apply_dir(m0, v0);
                let vwPred = vwNow + vec3<f32>(0.0, -gravG * dt, 0.0);
                let tTr    = make_translator(vwPred * dt);
                let cOut   = catto_gyro_omega(s6jBodies.iner[b], dt, vec3<f32>(0.0), w0);
                let wPred  = cOut.xyz;
                let uRot   = cayley_step(Bivector(wPred * dt, vec3<f32>(0.0)));
                let mPred  = motor_mul(tTr, motor_mul(m0, uRot));
                let vBody  = unit_motor_apply_dir(motor_rev(mPred), vwPred);
                s6jBodies.m[b]     = mPred;
                s6jBodies.bE[b]    = vec4<f32>(wPred, 1.0);
                s6jBodies.bI[b]    = vec4<f32>(vBody, 0.0);
                s6jBodies.bPreE[b] = vec4<f32>(wPred, 0.0);
                s6jBodies.bPreI[b] = vec4<f32>(vBody, 0.0);
            } else if (role == 2u) {
                s6jBodies.m[b]     = motor_mul(m0, cayley_step(Bivector(w0 * dt, v0 * dt)));
                s6jBodies.bPreE[b] = vec4<f32>(w0, 0.0);
                s6jBodies.bPreI[b] = vec4<f32>(v0, 0.0);
            }
        }
        storageBarrier();

        // Phase 2 Pass 1 (Injective per manifold m): evaluate point-level XPBD from snapshot
        for (var mi: u32 = lid; mi < nMf; mi += WORKGROUP_SIZE) {
            let info = s6jMfs.manifolds[mi].infoU;
            let iA   = info.x; let iB = info.y; let nPts = min(info.z, 4u);
            let hasB = iB < nB;
            let dynB = hasB && (u32(s6jBodies.aabbMax[iB].w + 0.5) == 1u);
            let mA   = s6jBodies.m[iA]; let invA = s6jBodies.invIner[iA];
            var mB   = id_motor(); var invB = vec4<f32>(0.0);
            var bB   = zero_biv();
            if (hasB) {
                mB = s6jBodies.m[iB];
                bB = Bivector(s6jBodies.bPreE[iB].xyz, s6jBodies.bPreI[iB].xyz);
                if (dynB) { invB = s6jBodies.invIner[iB]; }
            }
            let bA  = Bivector(s6jBodies.bPreE[iA].xyz, s6jBodies.bPreI[iA].xyz);
            let piB = s6jMfs.manifolds[mi].planeB;
            let nW  = unit_motor_apply_dir(mB, piB.xyz);
            var accA = zero_biv(); var accB = zero_biv(); var penM: f32 = 0.0;
            for (var k: u32 = 0u; k < nPts; k += 1u) {
                let rA   = s6jMfs.manifolds[mi].pts[k].rA.xyz;
                let g    = speculative_gap(mA, mB, piB, rA);
                penM     = max(penM, max(0.0, -g));
                let pAw  = unit_motor_apply_point(mA, rA);
                let lW   = make_ray_line(pAw, nW);
                let lA   = unit_motor_pullback_line(mA, lW);
                let lB   = unit_motor_pullback_line(mB, lW);
                let wA   = effective_inv_mass_inv(invA, lA);
                let wB   = effective_inv_mass_inv(invB, lB);
                let vnP  = dual_pairing(bA, lA) - dual_pairing(bB, lB);
                let xRes = xpbd_normal_delta(g, 0.0, wA, wB, alphaT);
                let dLam = xRes.y;
                accA = biv_add(accA, biv_scale( dLam, apply_inv_inertia_inv(invA, lA)));
                if (dynB) { accB = biv_add(accB, biv_scale(-dLam, apply_inv_inertia_inv(invB, lB))); }
                s6jMfs.manifolds[mi].pts[k].rA.w = xRes.x;
                s6jMfs.manifolds[mi].pts[k].wPos = vec4<f32>(pAw, g);
                s6jMfs.manifolds[mi].pts[k].aux  = vec4<f32>(vnP, 0.0, 0.0, 0.0);
            }
            s6jMfs.manifolds[mi].normW = vec4<f32>(nW, max(s6jMfs.manifolds[mi].normW.w, penM));
            s6jMfs.jacDeltaAE[mi] = vec4<f32>(accA.e, 0.0);
            s6jMfs.jacDeltaAI[mi] = vec4<f32>(accA.i, 0.0);
            s6jMfs.jacDeltaBE[mi] = vec4<f32>(accB.e, 0.0);
            s6jMfs.jacDeltaBI[mi] = vec4<f32>(accB.i, 0.0);
        }
        storageBarrier();

        // Phase 2 Pass 2 (Injective per dynamic body b): CSR Gather reduction (ZERO atomics!)
        for (var b: u32 = lid; b < nB; b += WORKGROUP_SIZE) {
            if (u32(s6jBodies.aabbMax[b].w + 0.5) != 1u) { continue; }
            let st = s6jCSR.incStart[b];
            let en = s6jCSR.incEnd[b];
            var sumE = vec3<f32>(0.0);
            var sumI = vec3<f32>(0.0);
            for (var k: u32 = st; k < en; k += 1u) {
                let mi = s6jCSR.csrManifolds[k];
                if (s6jMfs.manifolds[mi].infoU.x == b) {
                    sumE += s6jMfs.jacDeltaAE[mi].xyz;
                    sumI += s6jMfs.jacDeltaAI[mi].xyz;
                } else {
                    sumE += s6jMfs.jacDeltaBE[mi].xyz;
                    sumI += s6jMfs.jacDeltaBI[mi].xyz;
                }
            }
            s6jBodies.m[b] = motor_mul(s6jBodies.m[b], cayley_step(Bivector(omega * sumE, omega * sumI)));
        }
        storageBarrier();

        // Phase 3: Study cleanup + log velocity recovery
        for (var b: u32 = lid; b < nB; b += WORKGROUP_SIZE) {
            if (u32(s6jBodies.aabbMax[b].w + 0.5) != 1u) { continue; }
            let mCur = s6jBodies.m[b];
            let sn   = study_norm(mCur);
            s6jBodies.bPreE[b].w = max(s6jBodies.bPreE[b].w, abs(sn.x - 1.0) + abs(sn.y));
            let mClean = spin_normalize(mCur);
            let bRec   = vel_recovery(dt, s6jBodies.mPrev[b], mClean);
            s6jBodies.m[b]  = mClean;
            s6jBodies.bE[b] = vec4<f32>(bRec.e, 1.0);
            s6jBodies.bI[b] = vec4<f32>(bRec.i, 0.0);
        }
        storageBarrier();

        // Phase 4 (Jacobi CSR Gather velocity dissipation — atomic 0!)
        for (var mi: u32 = lid; mi < nMf; mi += WORKGROUP_SIZE) {
            let info = s6jMfs.manifolds[mi].infoU;
            let iA   = info.x; let iB = info.y; let nPts = min(info.z, 4u);
            let hasB = iB < nB;
            let dynB = hasB && (u32(s6jBodies.aabbMax[iB].w + 0.5) == 1u);
            let mA   = s6jBodies.m[iA]; let invA = s6jBodies.invIner[iA];
            let bA   = Bivector(s6jBodies.bE[iA].xyz, s6jBodies.bI[iA].xyz);
            var mB   = id_motor(); var invB = vec4<f32>(0.0); var bB = zero_biv();
            if (hasB) {
                mB = s6jBodies.m[iB];
                bB = Bivector(s6jBodies.bE[iB].xyz, s6jBodies.bI[iB].xyz);
                if (dynB) { invB = s6jBodies.invIner[iB]; }
            }
            let nW = unit_motor_apply_dir(mB, s6jMfs.manifolds[mi].planeB.xyz);
            var dVA = zero_biv(); var dVB = zero_biv();
            for (var k: u32 = 0u; k < nPts; k += 1u) {
                let lamN = s6jMfs.manifolds[mi].pts[k].rA.w;
                if (lamN <= 0.0) { continue; }
                let rA    = s6jMfs.manifolds[mi].pts[k].rA.xyz;
                let vnPre = s6jMfs.manifolds[mi].pts[k].aux.x;
                let pAw   = unit_motor_apply_point(mA, rA);
                let lW    = make_ray_line(pAw, nW);
                let lA    = unit_motor_pullback_line(mA, lW);
                let lB    = unit_motor_pullback_line(mB, lW);
                let wA    = effective_inv_mass_inv(invA, lA);
                let wB    = effective_inv_mass_inv(invB, lB);
                let vn    = dual_pairing(bA, lA) - dual_pairing(bB, lB);
                let jR    = one_sided_restitution_j(lamN, vnPre, vn, restE, gravG, dt, wA, wB);
                dVA = biv_add(dVA, biv_scale( jR, apply_inv_inertia_inv(invA, lA)));
                if (dynB) { dVB = biv_add(dVB, biv_scale(-jR, apply_inv_inertia_inv(invB, lB))); }
                let rBCur = unit_motor_apply_point(motor_rev(mB), pAw);
                let vRel  = point_vel_world(mA, bA, rA) - select(vec3<f32>(0.0), point_vel_world(mB, bB, rBCur), hasB);
                let vT    = vRel - nW * dot(vRel, nW);
                let vtL2  = dot(vT, vT);
                if (vtL2 > SLIP_EPS * SLIP_EPS) {
                    let vtLen = sqrt(vtL2);
                    let ltW   = make_ray_line(pAw, vT / vtLen);
                    let ltA   = unit_motor_pullback_line(mA, ltW);
                    let ltB   = unit_motor_pullback_line(mB, ltW);
                    let wtSum = effective_inv_mass_inv(invA, ltA) + effective_inv_mass_inv(invB, ltB);
                    let jt    = min(muK * (lamN / dt), vtLen / max(wtSum, 1e-8));
                    dVA = biv_add(dVA, biv_scale(-jt, apply_inv_inertia_inv(invA, ltA)));
                    if (dynB) { dVB = biv_add(dVB, biv_scale( jt, apply_inv_inertia_inv(invB, ltB))); }
                }
            }
            s6jMfs.jacDeltaAE[mi] = vec4<f32>(dVA.e, 0.0);
            s6jMfs.jacDeltaAI[mi] = vec4<f32>(dVA.i, 0.0);
            s6jMfs.jacDeltaBE[mi] = vec4<f32>(dVB.e, 0.0);
            s6jMfs.jacDeltaBI[mi] = vec4<f32>(dVB.i, 0.0);
        }
        storageBarrier();
        for (var b: u32 = lid; b < nB; b += WORKGROUP_SIZE) {
            if (u32(s6jBodies.aabbMax[b].w + 0.5) != 1u) { continue; }
            let st = s6jCSR.incStart[b];
            let en = s6jCSR.incEnd[b];
            var sumE = vec3<f32>(0.0); var sumI = vec3<f32>(0.0);
            for (var k: u32 = st; k < en; k += 1u) {
                let mi = s6jCSR.csrManifolds[k];
                if (s6jMfs.manifolds[mi].infoU.x == b) {
                    sumE += s6jMfs.jacDeltaAE[mi].xyz; sumI += s6jMfs.jacDeltaAI[mi].xyz;
                } else {
                    sumE += s6jMfs.jacDeltaBE[mi].xyz; sumI += s6jMfs.jacDeltaBI[mi].xyz;
                }
            }
            s6jBodies.bE[b] = vec4<f32>(s6jBodies.bE[b].xyz + omega * sumE, 1.0);
            s6jBodies.bI[b] = vec4<f32>(s6jBodies.bI[b].xyz + omega * sumI, 0.0);
        }
        storageBarrier();
    }
}

// ===========================================================================
// Stage 7: Zero-Atomic Telemetry Aggregation & 192-Frame Ring History
// ===========================================================================
@group(0) @binding(0) var<uniform> s7Params: FrameParams;
@group(0) @binding(1) var<storage, read> s7Bodies: BodySoA;
@group(0) @binding(2) var<storage, read> s7Mfs: ManifoldBuf;
@group(0) @binding(3) var<storage, read> s7Buckets: ColorBucketsBuf;
@group(0) @binding(4) var<storage, read_write> s7Tel: TelemetryBuf;

@compute @workgroup_size(1, 1, 1)
fn stage7_telemetry_history() {
    let isPaused = s7Params.flags0.y > 0.5;
    let doStep   = s7Params.flags0.z > 0.5;
    let frameDt  = clamp(s7Params.simParams.z, 0.004, 0.033);
    let nB       = min(s7Bodies.metaU.x, MAX_BODIES);
    let nMf      = min(s7Mfs.header.x, MAX_MANIFOLDS);

    var maxPen: f32  = 0.0;
    var minJR:  f32  = 0.0;
    for (var m: u32 = 0u; m < nMf; m += 1u) {
        maxPen = max(maxPen, s7Mfs.manifolds[m].normW.w);
        minJR  = min(minJR,  s7Mfs.manifolds[m].pts[0u].aux.w);
    }
    var preErr: f32 = 0.0;
    var totKE:  f32 = 0.0;
    var jacDiv: f32 = s7Tel.metrics2.w;
    for (var b: u32 = 0u; b < nB; b += 1u) {
        if (u32(s7Bodies.aabbMax[b].w + 0.5) != 1u) { continue; }
        preErr = max(preErr, s7Bodies.bPreE[b].w);
        let pC = unit_motor_apply_point(s7Bodies.m[b], vec3<f32>(0.0));
        let sn = study_norm(s7Bodies.m[b]);
        if (!(abs(pC.x) < 22.0 && abs(pC.y) < 22.0 && abs(pC.z) < 22.0) || !(sn.x > 1e-4 && sn.x < 1e4)) {
            jacDiv = 1.0;
        } else {
            totKE += kinetic_energy_b(s7Bodies.iner[b], Bivector(s7Bodies.bE[b].xyz, s7Bodies.bI[b].xyz));
        }
    }
    let topIdx   = min(u32(s7Bodies.kinState.z + 0.5), max(nB, 1u) - 1u);
    let topY     = unit_motor_apply_point(s7Bodies.m[topIdx], vec3<f32>(0.0)).y;
    let idealTop = s7Bodies.kinState.w;
    let simTime  = select(s7Tel.metrics0.z, s7Tel.metrics0.z + frameDt, !isPaused && doStep && jacDiv < 0.5);

    s7Tel.metrics0 = vec4<f32>(maxPen, preErr, simTime, topY);
    s7Tel.metrics1 = vec4<f32>(f32(nMf), f32(s7Buckets.header0.x), f32(s7Buckets.header0.z), f32(s7Buckets.header0.w));
    s7Tel.metrics2 = vec4<f32>(f32(s7Buckets.header1.x), f32(s7Buckets.header1.y), totKE, jacDiv);
    s7Tel.metrics3 = vec4<f32>(minJR, f32(s7Mfs.header.x), f32(s7Mfs.header.y), f32(s7Buckets.header1.w));

    if ((!isPaused && doStep) || s7Tel.histMeta.y == 0u) {
        let head  = s7Tel.histMeta.x % HIST_LEN;
        let count = min(s7Tel.histMeta.y + 1u, HIST_LEN);
        let logU  = log(max(preErr, 1e-8)) / log(10.0);
        s7Tel.histA[head] = vec4<f32>(maxPen, logU, topY, totKE);
        s7Tel.histB[head] = vec4<f32>(f32(s7Buckets.header0.x), f32(nMf), f32(s7Buckets.header1.y), idealTop);
        s7Tel.histMeta    = vec4<u32>((head + 1u) % HIST_LEN, count, 0u, 0u);
    }
}

// ===========================================================================
// Fullscreen Pure-PGA 3D Renderer + Real-Time Manifold Color-Graph Overlay +
// Right-Side 3-Card Live Analytics (Color Bucket Histogram, TopY/Pen, Study)
// (ZERO 4x4 projection/view/model matrices)
// ===========================================================================
@group(0) @binding(0) var<uniform> rParams: FrameParams;
@group(0) @binding(1) var<storage, read> rBodies: BodySoA;
@group(0) @binding(2) var<storage, read> rMfs: ManifoldBuf;
@group(0) @binding(3) var<storage, read> rBuckets: ColorBucketsBuf;
@group(0) @binding(4) var<storage, read> rTel: TelemetryBuf;

@vertex
fn vs_fullscreen(@builtin(vertex_index) vid: u32) -> @builtin(position) vec4<f32> {
    var pos = array<vec2<f32>, 3>(
        vec2<f32>(-1.0, -1.0),
        vec2<f32>( 3.0, -1.0),
        vec2<f32>(-1.0,  3.0)
    );
    return vec4<f32>(pos[vid], 0.0, 1.0);
}

// Discrete book-harmonized color palette for graph coloring classes chi(m)
fn graph_color_rgb(c: u32) -> vec3<f32> {
    let idx = c % 8u;
    if (idx == 0u) { return vec3<f32>(0.07, 0.58, 0.50); } // Emerald Teal
    if (idx == 1u) { return vec3<f32>(0.84, 0.30, 0.24); } // Vermilion Coral
    if (idx == 2u) { return vec3<f32>(0.88, 0.58, 0.14); } // Ochre Amber
    if (idx == 3u) { return vec3<f32>(0.20, 0.44, 0.78); } // Cobalt Blue
    if (idx == 4u) { return vec3<f32>(0.54, 0.32, 0.72); } // Iris Violet
    if (idx == 5u) { return vec3<f32>(0.16, 0.64, 0.34); } // Forest Jade
    if (idx == 6u) { return vec3<f32>(0.78, 0.30, 0.54); } // Crimson Rose
    return vec3<f32>(0.34, 0.48, 0.58);                    // Slate Steel
}

fn seg_dist_sq(p: vec2<f32>, a: vec2<f32>, b: vec2<f32>) -> f32 {
    let ab = b - a;
    let d2 = dot(ab, ab);
    if (d2 < 1e-8) { let q = p - a; return dot(q, q); }
    let t = clamp(dot(p - a, ab) / d2, 0.0, 1.0);
    let q = p - (a + ab * t);
    return dot(q, q);
}

fn soft_sq(dSq: f32, rInSq: f32, rOutSq: f32) -> f32 {
    let u = clamp((rOutSq - dSq) / max(rOutSq - rInSq, 1e-9), 0.0, 1.0);
    return u * u * (3.0 - 2.0 * u);
}

fn hit_ray_seg_sq(ro: vec3<f32>, rd: vec3<f32>, a: vec3<f32>, b: vec3<f32>, radSq: f32, maxT: f32) -> f32 {
    let ab = b - a; let w0 = ro - a;
    let A = dot(rd, rd); let B = dot(rd, ab); let C = dot(ab, ab);
    let D = dot(rd, w0); let E = dot(ab, w0);
    let det = A * C - B * B;
    var u: f32 = 0.0;
    if (det > 1e-7) { u = clamp((A * E - B * D) / det, 0.0, 1.0); }
    let t = (B * u - D) / max(A, 1e-7);
    if (t <= 0.05 || t >= maxT) { return -1.0; }
    let diff = (ro + rd * t) - (a + ab * u);
    if (dot(diff, diff) <= radSq) { return t; }
    return -1.0;
}

fn hit_ray_ball_sq(ro: vec3<f32>, rd: vec3<f32>, center: vec3<f32>, radSq: f32, maxT: f32) -> f32 {
    let oc = center - ro;
    let t  = dot(oc, rd) / max(dot(rd, rd), 1e-7);
    if (t <= 0.05 || t >= maxT) { return -1.0; }
    let d = (ro + rd * t) - center;
    if (dot(d, d) <= radSq) { return t; }
    return -1.0;
}

fn r_shadow_factor(pHit: vec3<f32>, lDir: vec3<f32>, nB: u32) -> f32 {
    let ro  = pHit + lDir * 0.016;
    let lSh = make_ray_line(ro, lDir);
    for (var bi: u32 = 0u; bi < nB; bi += 1u) {
        let m    = rBodies.m[bi];
        let h    = rBodies.half[bi].xyz;
        let lLoc = unit_motor_pullback_line(m, lSh);
        let pLoc = unit_motor_apply_point(motor_rev(m), ro);
        let hit  = ray_slab_hit(lLoc, pLoc, -h, h, 0.01, 20.0);
        if (hit.z > 0.5) { return 0.60; }
    }
    return 1.0;
}

fn r_shade_box(qLoc: vec3<f32>, hExt: vec3<f32>, mWorld: Motor, bi: u32, role: u32, scenario: u32, lightDir: vec3<f32>) -> vec3<f32> {
    let ax = abs(qLoc.x) / max(hExt.x, 1e-4);
    let ay = abs(qLoc.y) / max(hExt.y, 1e-4);
    let az = abs(qLoc.z) / max(hExt.z, 1e-4);
    var nLoc = vec3<f32>(0.0, 1.0, 0.0);
    if (ax >= ay && ax >= az) { nLoc = vec3<f32>(select(-1.0, 1.0, qLoc.x > 0.0), 0.0, 0.0); }
    else if (ay >= ax && ay >= az) { nLoc = vec3<f32>(0.0, select(-1.0, 1.0, qLoc.y > 0.0), 0.0); }
    else { nLoc = vec3<f32>(0.0, 0.0, select(-1.0, 1.0, qLoc.z > 0.0)); }

    var baseCol = vec3<f32>(0.78, 0.74, 0.66);
    if (role == 2u) {
        // Kinematic pusher (B_stat): vivid indigo/cobalt with diagonal hazard stripe
        baseCol = vec3<f32>(0.24, 0.36, 0.74);
        let stripe = fract((qLoc.x + qLoc.y + qLoc.z) * 4.2) < 0.35;
        if (stripe) { baseCol = vec3<f32>(0.90, 0.68, 0.22); }
    } else if (rParams.flags1.z > 0.5) {
        // Optional muted warm limestone so colored graph edges pop dramatically
        baseCol = vec3<f32>(0.83, 0.80, 0.74);
    } else {
        if (scenario == 0u) {
            // Anisotropic 1x3x1 tower alternating sage/slate/terracotta
            if (bi == 0u)      { baseCol = vec3<f32>(0.18, 0.45, 0.54); }
            else if (bi == 1u) { baseCol = vec3<f32>(0.14, 0.54, 0.46); }
            else if (bi == 2u) { baseCol = vec3<f32>(0.76, 0.53, 0.24); }
            else if (bi == 3u) { baseCol = vec3<f32>(0.26, 0.43, 0.68); }
            else               { baseCol = vec3<f32>(0.74, 0.35, 0.26); }
        } else if (scenario == 1u) {
            // Warm terracotta/sandstone bricks
            let row = bi / 4u;
            let alt = ((bi + row) & 1u) == 0u;
            baseCol = select(vec3<f32>(0.70, 0.42, 0.31), vec3<f32>(0.79, 0.55, 0.38), alt);
        } else {
            // 3D Pyramid tiers: slate base -> teal mid -> gold apex
            if (bi < 9u)       { baseCol = select(vec3<f32>(0.34, 0.48, 0.58), vec3<f32>(0.44, 0.57, 0.65), (bi & 1u) == 0u); }
            else if (bi < 13u) { baseCol = vec3<f32>(0.16, 0.56, 0.50); }
            else               { baseCol = vec3<f32>(0.84, 0.58, 0.18); }
        }
    }
    if (ay >= ax && ay >= az && qLoc.y > 0.0 && role == 1u) {
        baseCol = mix(baseCol, vec3<f32>(0.97, 0.95, 0.90), 0.20);
    }
    let nW   = unit_motor_apply_dir(mWorld, nLoc);
    let ndl  = max(0.0, dot(nW, lightDir));
    let fill = max(0.0, dot(nW, normalize(vec3<f32>(-0.45, 0.38, 0.62))));
    var col  = baseCol * (0.38 + 0.62 * ndl + 0.20 * fill);
    let max2 = max(min(ax, ay), max(min(ay, az), min(ax, az)));
    if (max2 > 0.935) { col = col * 0.48; }
    return clamp(col, vec3<f32>(0.0), vec3<f32>(1.0));
}

fn render_stage_3d(fragPos: vec4<f32>, stageW: f32, h: f32) -> vec3<f32> {
    let scenario   = u32(rParams.viewport.z + 0.5);
    let solverMode = u32(rParams.viewport.w + 0.5);
    let showGraph  = rParams.flags0.w > 0.5;
    let nB         = min(rBodies.metaU.x, MAX_BODIES);
    let nMf        = min(rMfs.header.x, MAX_MANIFOLDS);

    let stageDim = min(stageW, h);
    let sx       =  (fragPos.x - 0.5 * stageW) * (2.0 / stageDim);
    let sy       = -(fragPos.y - 0.5 * h)      * (2.0 / stageDim);
    let camO     = rBodies.camPosFocal.xyz;
    let focal    = rBodies.camPosFocal.w;
    let rd       = unit_motor_apply_dir(rBodies.camMotor, vec3<f32>(sx, sy, -focal));
    let lCam     = make_ray_line(camO, rd);
    let lightDir = normalize(vec3<f32>(0.48, 0.86, 0.62));

    let bgT = clamp(fragPos.y / max(h, 1.0), 0.0, 1.0);
    var col = mix(vec3<f32>(0.962, 0.956, 0.940), vec3<f32>(0.902, 0.892, 0.868), bgT);
    var bestT: f32 = 1e6;
    var hitAny     = false;
    var hitCol     = col;

    // 1. Studio floor (y = 0)
    if (rd.y < -1e-4) {
        let flH = ray_plane_param(lCam, camO, vec4<f32>(0.0, 1.0, 0.0, 0.0));
        if (abs(flH.y) > 1e-6 && flH.x > 0.05 && flH.x < 45.0) {
            let fp = camO + rd * flH.x;
            if (abs(fp.x) < 10.0 && abs(fp.z) < 10.0) {
                bestT  = flH.x;
                hitAny = true;
                let gx = abs(fract(fp.x * 1.0 + 0.5) - 0.5);
                let gz = abs(fract(fp.z * 1.0 + 0.5) - 0.5);
                var fc = vec3<f32>(0.922, 0.912, 0.888);
                if (gx < 0.018 || gz < 0.018) { fc -= vec3<f32>(0.055); }
                fc *= r_shadow_factor(fp, lightDir, nB);
                let fog = clamp((fp.x * fp.x + fp.z * fp.z - 18.0) / 56.0, 0.0, 1.0);
                hitCol = mix(fc, col, fog);
            }
        }
    }

    // 2. Raycast all OBB rigid bodies (dynamic + kinematic)
    for (var bi: u32 = 0u; bi < nB; bi += 1u) {
        let m    = rBodies.m[bi];
        let hB   = rBodies.half[bi].xyz;
        let role = u32(rBodies.aabbMax[bi].w + 0.5);
        let lLoc = unit_motor_pullback_line(m, lCam);
        let pLoc = unit_motor_apply_point(motor_rev(m), camO);
        let obbH = ray_slab_hit(lLoc, pLoc, -hB, hB, 0.05, bestT);
        if (obbH.z > 0.5 && obbH.x < bestT) {
            bestT  = obbH.x;
            hitAny = true;
            let qLoc = pLoc + lLoc.e * obbH.x;
            hitCol   = r_shade_box(qLoc, hB, m, bi, role, scenario, lightDir);
        }
    }

    // 3. Real-time Contact-Manifold Graph Coloring Overlay (@ADD.ColorNoRace)
    // Draws each manifold's 1..4 contact points & connecting manifold link colored by chi(m)!
    if (showGraph) {
        let dotRadSq = select(0.058 * 0.058, 0.072 * 0.072, scenario == 0u);
        let segRadSq = 0.024 * 0.024;
        for (var mi: u32 = 0u; mi < nMf; mi += 1u) {
            let mf   = rMfs.manifolds[mi];
            let nPts = min(mf.infoU.z, 4u);
            let cId  = rBuckets.mfColor[mi];
            if (cId == UNCOLORED) { continue; }
            let cRgb = graph_color_rgb(cId);
            var cSum = vec3<f32>(0.0);
            var actN: u32 = 0u;
            for (var k: u32 = 0u; k < nPts; k += 1u) {
                let pW = mf.pts[k].wPos.xyz;
                cSum += pW;
                actN += 1u;
                // Slight foreground bias (+0.28) keeps contact graph legible across seams
                let tDot = hit_ray_ball_sq(camO, rd, pW, dotRadSq, bestT + 0.30);
                if (tDot > 0.0) {
                    bestT  = min(bestT, tDot);
                    hitAny = true;
                    hitCol = cRgb;
                }
            }
            if (actN >= 2u) {
                // Connect contact manifold corners along the perimeter in color chi(m)
                for (var k: u32 = 0u; k < actN; k += 1u) {
                    let p0 = mf.pts[k].wPos.xyz;
                    let p1 = mf.pts[(k + 1u) % actN].wPos.xyz;
                    let tSeg = hit_ray_seg_sq(camO, rd, p0, p1, segRadSq, bestT + 0.26);
                    if (tSeg > 0.0) {
                        bestT  = min(bestT, tSeg);
                        hitAny = true;
                        hitCol = mix(cRgb, vec3<f32>(1.0), 0.14);
                    }
                }
            }
            // Draw short manifold color normal stem from centroid
            if (actN > 0u) {
                let cMid = cSum / f32(actN);
                let nW   = mf.normW.xyz;
                let tSt  = hit_ray_seg_sq(camO, rd, cMid - nW * 0.14, cMid + nW * 0.14, 0.028 * 0.028, bestT + 0.32);
                if (tSt > 0.0) {
                    bestT  = min(bestT, tSt);
                    hitAny = true;
                    hitCol = cRgb;
                }
            }
        }
    }

    if (hitAny) { col = hitCol; }

    // Top subtle solver status bar (Teal = Colored 4-Phase PGS, Coral = CSR-Jacobi 1.0, Amber = CSR-Jacobi 0.25)
    if (fragPos.y >= 10.0 && fragPos.y <= 15.0) {
        let u = fragPos.x / max(stageW, 1.0);
        if (u > 0.04 && u < 0.96) {
            if (solverMode == 0u)      { col = vec3<f32>(0.07, 0.58, 0.50); }
            else if (solverMode == 1u) { col = vec3<f32>(0.84, 0.28, 0.22); }
            else                       { col = vec3<f32>(0.86, 0.56, 0.14); }
        }
    }
    return clamp(col, vec3<f32>(0.0), vec3<f32>(1.0));
}

fn hist_ring_idx(k: u32, head: u32, count: u32) -> u32 {
    let start = (head + HIST_LEN - count) % HIST_LEN;
    return (start + k) % HIST_LEN;
}

// Render Right 42% 3-Card Live Analytics Panel
fn render_right_panels(fragPos: vec4<f32>, splitX: f32, w: f32, h: f32) -> vec3<f32> {
    let solverMode = u32(rParams.viewport.w + 0.5);
    let pad    = min(w, h) * 0.022;
    let cardX0 = splitX + pad * 0.7;
    let cardW  = max(w - cardX0 - pad, 10.0);
    let cardH  = max((h - 4.0 * pad) / 3.0, 10.0);
    let y0A    = pad;
    let y0B    = y0A + cardH + pad;
    let y0C    = y0B + cardH + pad;

    if (fragPos.x < splitX + 1.5) { return vec3<f32>(0.76, 0.73, 0.67); }
    let head  = rTel.histMeta.x % HIST_LEN;
    let count = min(rTel.histMeta.y, HIST_LEN);

    // -----------------------------------------------------------------------
    // Card A (Top): Live Color-Class Bucket Distribution Histogram & Point-Unit Ratio
    // -----------------------------------------------------------------------
    if (fragPos.x >= cardX0 && fragPos.x <= cardX0 + cardW && fragPos.y >= y0A && fragPos.y <= y0A + cardH) {
        let lx = fragPos.x - cardX0; let ly = fragPos.y - y0A;
        var c  = vec3<f32>(0.985, 0.981, 0.970);
        let mL = cardW * 0.06; let mR = cardW * 0.05; let mT = cardH * 0.14; let mB = cardH * 0.12;
        let pW = max(cardW - mL - mR, 1.0); let pH = max(cardH - mT - mB, 1.0);
        let px = lx - mL; let py = (cardH - mB) - ly;

        // Upper compact comparison bar: Manifold colors N_c (teal) vs Point-unit colors N_c^{pt} (coral)
        let nCols = max(rBuckets.header0.x, 1u);
        let ptCol = max(rBuckets.header1.y, nCols);
        if (ly >= cardH * 0.04 && ly <= cardH * 0.11 && px >= 0.0 && px <= pW) {
            let barU = px / pW;
            let mfFrac = clamp(f32(nCols) / f32(max(ptCol, 1u)), 0.0, 1.0);
            c = select(vec3<f32>(0.93, 0.80, 0.77), vec3<f32>(0.07, 0.58, 0.50), barU <= mfFrac);
        }

        if (px >= 0.0 && px <= pW && py >= 0.0 && py <= pH) {
            let showCols = max(rBuckets.header0.x, 1u);
            var maxBin: u32 = 1u;
            for (var ci: u32 = 0u; ci < min(showCols, 16u); ci += 1u) {
                maxBin = max(maxBin, rBuckets.colorEnd[ci] - rBuckets.colorStart[ci]);
            }
            for (var gi: i32 = 1; gi <= 3; gi += 1) {
                let gy = (f32(gi) * 0.25) * pH;
                if (abs(py - gy) < 0.85) { c = mix(c, vec3<f32>(0.80, 0.78, 0.72), 0.55); }
            }
            let slotW = pW / f32(showCols);
            let ci    = min(u32(px / max(slotW, 1.0)), showCols - 1u);
            let inSlot = (px - f32(ci) * slotW) / max(slotW, 1.0);
            if (inSlot > 0.12 && inSlot < 0.88) {
                let binCnt = rBuckets.colorEnd[ci] - rBuckets.colorStart[ci];
                let barH   = (f32(binCnt) / f32(maxBin)) * (pH * 0.90);
                if (py <= barH) {
                    let rgb = graph_color_rgb(ci);
                    let shade = 0.84 + 0.16 * (py / max(barH, 1.0));
                    c = rgb * shade;
                    // Subtle horizontal cell stripes representing individual manifolds |M_c|
                    let cellStep = barH / max(f32(binCnt), 1.0);
                    if (cellStep > 3.5 && fract(py / cellStep) < 0.08) {
                        c = mix(c, vec3<f32>(0.98, 0.97, 0.95), 0.45);
                    }
                }
            }
        }
        if ((abs(px) < 1.0 && py >= 0.0 && py <= pH) || (abs(py) < 1.0 && px >= 0.0 && px <= pW)) {
            c = vec3<f32>(0.48, 0.46, 0.42);
        }
        if (lx < 1.4 || lx > cardW - 1.4 || ly < 1.4 || ly > cardH - 1.4) { c = vec3<f32>(0.76, 0.73, 0.67); }
        return clamp(c, vec3<f32>(0.0), vec3<f32>(1.0));
    }

    // -----------------------------------------------------------------------
    // Card B (Middle): Top-Body Stability y_top(t) vs Ideal (dashed) & Max Penetration
    // -----------------------------------------------------------------------
    if (fragPos.x >= cardX0 && fragPos.x <= cardX0 + cardW && fragPos.y >= y0B && fragPos.y <= y0B + cardH) {
        let lx = fragPos.x - cardX0; let ly = fragPos.y - y0B;
        var c  = vec3<f32>(0.985, 0.981, 0.970);
        let mL = cardW * 0.06; let mR = cardW * 0.05; let mT = cardH * 0.10; let mB = cardH * 0.12;
        let pW = max(cardW - mL - mR, 1.0); let pH = max(cardH - mT - mB, 1.0);
        let px = lx - mL; let py = (cardH - mB) - ly;

        if (px >= 0.0 && px <= pW && py >= 0.0 && py <= pH) {
            let idealY = max(rBodies.kinState.w, 1.0);
            let yScale = idealY * 1.35;
            let yIdealPx = (idealY / yScale) * pH;
            for (var gi: i32 = 1; gi <= 3; gi += 1) {
                let gy = (f32(gi) * 0.25) * pH;
                if (abs(py - gy) < 0.85) { c = mix(c, vec3<f32>(0.80, 0.78, 0.72), 0.55); }
            }
            if (abs(py - yIdealPx) < 1.0 && fract(px * 0.13) < 0.60) {
                c = vec3<f32>(0.34, 0.38, 0.44);
            }
            if (count >= 2u) {
                let pt = vec2<f32>(px, py);
                let denomX = f32(HIST_LEN - 1u);
                var dTop: f32 = 1e9;
                var dPen: f32 = 1e9;
                for (var k: u32 = 0u; k < count - 1u; k += 1u) {
                    let h0 = rTel.histA[hist_ring_idx(k, head, count)];
                    let h1 = rTel.histA[hist_ring_idx(k + 1u, head, count)];
                    let x0 = (f32(k) / denomX) * pW;
                    let x1 = (f32(k + 1u) / denomX) * pW;
                    dTop = min(dTop, seg_dist_sq(pt, vec2<f32>(x0, clamp(h0.z / yScale, 0.0, 1.0) * pH), vec2<f32>(x1, clamp(h1.z / yScale, 0.0, 1.0) * pH)));
                    dPen = min(dPen, seg_dist_sq(pt, vec2<f32>(x0, clamp(h0.x / 0.25, 0.0, 1.0) * pH), vec2<f32>(x1, clamp(h1.x / 0.25, 0.0, 1.0) * pH)));
                }
                c = mix(c, vec3<f32>(0.88, 0.52, 0.14), soft_sq(dPen, 1.6, 4.8));
                let topCol = select(vec3<f32>(0.07, 0.58, 0.50), vec3<f32>(0.84, 0.26, 0.20), solverMode == 1u);
                c = mix(c, topCol, soft_sq(dTop, 2.2, 6.2));
            }
        }
        if ((abs(px) < 1.0 && py >= 0.0 && py <= pH) || (abs(py) < 1.0 && px >= 0.0 && px <= pW)) {
            c = vec3<f32>(0.48, 0.46, 0.42);
        }
        if (lx < 1.4 || lx > cardW - 1.4 || ly < 1.4 || ly > cardH - 1.4) { c = vec3<f32>(0.76, 0.73, 0.67); }
        return clamp(c, vec3<f32>(0.0), vec3<f32>(1.0));
    }

    // -----------------------------------------------------------------------
    // Card C (Bottom): log10|M M~ - 1| Study Norm Preservation & Total Kinetic Energy
    // -----------------------------------------------------------------------
    if (fragPos.x >= cardX0 && fragPos.x <= cardX0 + cardW && fragPos.y >= y0C && fragPos.y <= y0C + cardH) {
        let lx = fragPos.x - cardX0; let ly = fragPos.y - y0C;
        var c  = vec3<f32>(0.985, 0.981, 0.970);
        let mL = cardW * 0.06; let mR = cardW * 0.05; let mT = cardH * 0.10; let mB = cardH * 0.12;
        let pW = max(cardW - mL - mR, 1.0); let pH = max(cardH - mT - mB, 1.0);
        let px = lx - mL; let py = (cardH - mB) - ly;

        if (px >= 0.0 && px <= pW && py >= 0.0 && py <= pH) {
            for (var gi: i32 = 1; gi <= 3; gi += 1) {
                let gy = (f32(gi) * 0.25) * pH;
                if (abs(py - gy) < 0.85) { c = mix(c, vec3<f32>(0.80, 0.78, 0.72), 0.55); }
            }
            if (count >= 2u) {
                let pt = vec2<f32>(px, py);
                let denomX = f32(HIST_LEN - 1u);
                var dU:  f32 = 1e9;
                var dKE: f32 = 1e9;
                for (var k: u32 = 0u; k < count - 1u; k += 1u) {
                    let h0 = rTel.histA[hist_ring_idx(k, head, count)];
                    let h1 = rTel.histA[hist_ring_idx(k + 1u, head, count)];
                    let x0 = (f32(k) / denomX) * pW;
                    let x1 = (f32(k + 1u) / denomX) * pW;
                    let l0 = clamp((h0.y + 8.0) / 8.0, 0.0, 1.0);
                    let l1 = clamp((h1.y + 8.0) / 8.0, 0.0, 1.0);
                    let k0 = clamp(h0.w / 24.0, 0.0, 1.0);
                    let k1 = clamp(h1.w / 24.0, 0.0, 1.0);
                    dU  = min(dU,  seg_dist_sq(pt, vec2<f32>(x0, l0 * pH), vec2<f32>(x1, l1 * pH)));
                    dKE = min(dKE, seg_dist_sq(pt, vec2<f32>(x0, k0 * pH), vec2<f32>(x1, k1 * pH)));
                }
                c = mix(c, vec3<f32>(0.20, 0.44, 0.78), soft_sq(dKE, 1.8, 5.4));
                c = mix(c, vec3<f32>(0.07, 0.58, 0.50), soft_sq(dU,  2.0, 6.0));
            }
        }
        if ((abs(px) < 1.0 && py >= 0.0 && py <= pH) || (abs(py) < 1.0 && px >= 0.0 && px <= pW)) {
            c = vec3<f32>(0.48, 0.46, 0.42);
        }
        if (lx < 1.4 || lx > cardW - 1.4 || ly < 1.4 || ly > cardH - 1.4) { c = vec3<f32>(0.76, 0.73, 0.67); }
        return clamp(c, vec3<f32>(0.0), vec3<f32>(1.0));
    }

    return vec3<f32>(0.935, 0.928, 0.910);
}

@fragment
fn fs_ch16_phys(@builtin(position) fragPos: vec4<f32>) -> @location(0) vec4<f32> {
    let w      = rParams.viewport.x;
    let h      = rParams.viewport.y;
    let splitX = w * 0.58;
    var col: vec3<f32>;
    if (fragPos.x < splitX) {
        col = render_stage_3d(fragPos, splitX, h);
    } else {
        col = render_right_panels(fragPos, splitX, w, h);
    }
    return vec4<f32>(clamp(col, vec3<f32>(0.0), vec3<f32>(1.0)), 1.0);
}
