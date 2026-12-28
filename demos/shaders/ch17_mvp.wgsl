// ==========================================================================
// DEMO.Ch17MVP — Completed MVP "The PFR3D Showcase"
// 14-Stage Single-CommandEncoder Zero-Copy, Zero-Atomic, Zero-mat4x4 Engine
// AUTO-GENERATED from Haskell SSOT (Pfr3d.Codegen.Ch17MVP).
// DO NOT HAND-EDIT: regenerate via `make -C haskell gen-ch17`.
//
// Statically verified invariants (@ENG.EndToEndMVP):
//   * ZERO atomic types / atomic* builtins across all 14 stages (@GPU.ModelDef(4))
//   * ZERO mat2x2..mat4x4 matrices (@ADD.CapSeal(2))
//   * Max workgroup shared memory == 3,720 B (Stage C6, 22.7% of 16 KB)
//   * Stage B6 (4-phase PGS) workgroup shared memory == STRICTLY 4 B
//   * FrameParams == 256 B, TelemetryOut == 96 B (352 B/frame O(1) host BW)
//   * Zero-copy BodySoA_A bridge from Stage B6 physics -> Stage C1/C6 rasterizer
//   * Even 4-pass radix sort (B5, C4) strictly returns sorted data to plane A
// ==========================================================================

const MAX_BODIES: u32     = 16u;
const MAX_BROAD_PAIRS: u32 = 256u;
const MAX_CAND_MFS: u32   = 256u;
const MAX_MANIFOLDS: u32  = 128u;
const MAX_COLOR_CAP: u32  = 64u;
const UNCOLORED: u32      = 0xFFFFFFFFu;
const SPEC_MARGIN: f32    = 0.045;
const SLIP_EPS: f32       = 1.0e-7;
const WORKGROUP_SIZE: u32 = 256u;

struct Motor {
    q0: vec4<f32>, // (s, e23, e31, e12)
    q1: vec4<f32>, // (e01, e02, e03, e0123)
};

struct Bivector {
    e: vec3<f32>,  // (e23, e31, e12)
    i: vec3<f32>,  // (e01, e02, e03)
};

struct RayPair {
    line:   Bivector,
    origin: vec3<f32>,
    pad:    f32,
};

struct IKResult {
    rawMidPSq:      vec4<f32>, // (rawMid.xyz, rawP^2)
    effTargetFlags: vec4<f32>, // (c2Eff.xyz, isClamped)
    elbowPlusHSq:   vec4<f32>, // (p_+.xyz, rawH^2)
    elbowMinus:     vec4<f32>, // (p_-.xyz, 0)
};

// Exact 256-byte O(1) CPU -> GPU Uniform payload (16 x vec4, @ENG.CoarseFineSplit(2))
struct FrameParams {
    u0:  vec4<u32>, // (width, height, tilesX, tilesY)
    u1:  vec4<u32>, // (displayMode 0..3, aaMode 0..2, solverMode 0..2, flags)
    u2:  vec4<u32>, // (towerTiers 5..8, nSub 1..16, maxPairs, numTriSlots)
    u3:  vec4<u32>, // (numTris, numSpheres=4, totalSlots, ikBranch 0=p+/1=p-)
    f0:  vec4<f32>, // (frameDt, hostTimeSec, zNear, focal)
    f1:  vec4<f32>, // (compliance, muS, muK, restE)
    f2:  vec4<f32>, // (gravG, jacOmega, lightYaw, shadowBias)
    f3:  vec4<f32>, // (ikTargX, ikTargY, ikTargZ, ikSweepSpeed)
    f4:  vec4<f32>, // (camYaw, camPitch, camDist, camBlendU)
    f5:  vec4<f32>, // (camFromYaw, camFromPitch, camFromDist, camFromLookY)
    f6:  vec4<f32>, // (camToYaw, camToPitch, camToDist, camToLookY)
    f7:  vec4<f32>, // (ikShoulderX, ikShoulderY, ikShoulderZ, ikL1)
    f8:  vec4<f32>, // (ikL2, ikTipHalf, camLookX, camLookY)
    f9:  vec4<f32>, // (camLookZ, camFromLookX, camToLookX, pad)
    f10: vec4<f32>, // reserved (16-byte aligned)
    f11: vec4<f32>, // reserved (16-byte aligned)
}; // 16 * 16 = 256 B

struct RadixPassUniform {
    bitShift: u32,
    pad0:     u32,
    pad1:     u32,
    pad2:     u32,
};

// Shared Unified SoA Rigid-Body Buffer (3,552 B each; ping-pong BodySoA_A / BodySoA_B)
struct BodySoA {
    metaU:       vec4<u32>,            // (numPhysBodies, nTiers, floorBodyId, initFlag)
    camMotor:    Motor,                // 32 B
    camRev:      Motor,                // 32 B
    camPosFocal: vec4<f32>,            // (camPos.xyz, focal)
    lightPos:    vec4<f32>,            // (lightPos.xyz, 0)
    lightCol:    vec4<f32>,            // (lightCol.xyz, 0)
    ikState0:    vec4<f32>,            // (sweepPhase, simTime, topIdx, idealTop)
    ikState1:    vec4<f32>,            // (ikRawPSq, ikClamped, jacDiv, numVisualBodies)
    ikJoints:    array<vec4<f32>, 4>,  // world (shoulder, elbow, effTip, rawTarget) + radius in .w
    m:           array<Motor, 16>,
    mPrev:       array<Motor, 16>,
    bE:          array<vec4<f32>, 16>, // (.xyz = omega, .w = role: 0=off,1=dyn,2=kin,3=armLink)
    bI:          array<vec4<f32>, 16>, // (.xyz = vBody, .w = 0)
    bPreE:       array<vec4<f32>, 16>, // (.xyz = omegaPre, .w = preCleanStudyErr)
    bPreI:       array<vec4<f32>, 16>, // (.xyz = vBodyPre, .w = 0)
    halfExt:     array<vec4<f32>, 16>, // (.xyz = half extents, .w = mass)
    iner:        array<vec4<f32>, 16>, // (m, J1, J2, J3)
    invIner:     array<vec4<f32>, 16>, // (1/m, 1/J1, 1/J2, 1/J3)
    albedoRg:    array<vec4<f32>, 16>, // (r, g, b, roughness)
    matExtra:    array<vec4<f32>, 16>, // (f0, roleF, 0, 0)
}; // 3,552 B

struct BroadBuf {
    header:      vec4<u32>,            // (numCandPairs, numRawPairs, 0, 0)
    aabbMin:     array<vec4<f32>, 16>, // .xyz = min, .w = effMargin
    aabbMax:     array<vec4<f32>, 16>, // .xyz = max, .w = role
    pairFlags:   array<u32, 256>,
    pairKeysRaw: array<u32, 256>,
    candPairs:   array<u32, 256>,
}; // 3,600 B

struct ContactPtBuf {
    rA:   vec4<f32>, // (.xyz = r_A, .w = lambda_n)
    wPos: vec4<f32>, // (.xyz = world contact point, .w = gap g)
    aux:  vec4<f32>, // (.x = vnPre, .y = lambda_t, .z = isSticking, .w = minJRest)
};

struct ManifoldItem {
    infoU:  vec4<u32>, // (bodyA in B_dyn, bodyB, numPts 1..4, active)
    planeB: vec4<f32>, // reference plane Pi_B in body B local frame
    normW:  vec4<f32>, // (.xyz = world normal B->A, .w = maxPen)
    pts:    array<ContactPtBuf, 4>,
}; // 240 B

struct CandMfBuf {
    header:  vec4<u32>,
    mfFlags: array<u32, 256>,
    candMfs: array<ManifoldItem, 256>,
}; // 62,480 B

struct ManifoldBuf {
    header:     vec4<u32>, // (numManifolds, totalPts, 0, 0)
    manifolds:  array<ManifoldItem, 128>,
    jacDeltaAE: array<vec4<f32>, 128>,
    jacDeltaAI: array<vec4<f32>, 128>,
    jacDeltaBE: array<vec4<f32>, 128>,
    jacDeltaBI: array<vec4<f32>, 128>,
}; // 38,928 B

struct CSRBuf {
    header:       vec4<u32>,
    incStart:     array<u32, 32>,
    incEnd:       array<u32, 32>,
    csrManifolds: array<u32, 256>,
    keysA:        array<u32, 256>,
    keysB:        array<u32, 256>,
}; // 3,344 B

struct ColorStateBuf {
    header0:     vec4<u32>, // (numColors, numManifolds, misRounds, maxConflictDeg)
    header1:     vec4<u32>, // (conflictCount, ptColorsEst, ptBarriersEst, zeroDropsOk)
    mfColor:     array<u32, 128>,
    bestPerBody: array<u32, 32>,
}; // 672 B

struct ColorBucketsBuf {
    header0:          vec4<u32>,
    header1:          vec4<u32>,
    colorStart:       array<u32, 68>,
    colorEnd:         array<u32, 68>,
    orderedManifolds: array<u32, 128>,
    mfColor:          array<u32, 128>,
    keysA:            array<u32, 128>,
    keysB:            array<u32, 128>,
}; // 2,624 B

struct TlasNode {
    bMin:        vec3<f32>,
    leftOrBody:  i32,
    bMax:        vec3<f32>,
    rightOrLeaf: i32,
}; // 32 B

struct SceneTlas {
    metaU:        vec4<u32>,            // (numLeaves, numNodes, activeMfViz, 0)
    tlasNodes:    array<TlasNode, 32>,  // 1,024 B (31-node complete binary flat TLAS)
    bodyColorIdx: array<u32, 16>,       // dominant live manifold color per body for Mode 2
    mfVizPosCol:  array<vec4<f32>, 32>, // (contactCenter.xyz, colorIdxF) for Mode 2 seams
}; // 1,616 B

// Exact 112-byte ABI per triangle slot (@RST.WorkCost(2))
struct TriSlot {
    e0:      vec4<f32>, // (a12, b12, c12, invVtet)
    e1:      vec4<f32>, // (a20, b20, c20, bitcast<f32>(slotMeta))
    e2:      vec4<f32>, // (a01, b01, c01, roughness)
    p0:      vec4<f32>, // (p0_cam.xyz, f0)
    p1:      vec4<f32>, // (p1_cam.xyz, 0.0)
    p2:      vec4<f32>, // (p2_cam.xyz, 0.0)
    nrmRect: vec4<f32>, // (n_world.xyz, bitcast<f32>(packedRect))
}; // 112 B

struct SphSlot {
    cenRad:  vec4<f32>, // (c_cam.xyz, radius)
    albedoR: vec4<f32>, // (albedo.rgb, roughness)
    extra:   vec4<f32>, // (f0, bitcast<f32>(sphIdx), bitcast<f32>(packedRect), bitcast<f32>(active))
}; // 48 B

struct TileRange {
    start: u32,
    end:   u32,
}; // 8 B

struct PipeMeta {
    rawTotalPairs:  u32,
    clampedPairs:   u32,
    overflowFlag:   u32,
    radixGroups:    u32,
    histLen:        u32,
    histScanBlocks: u32,
    activeTriSlots: u32,
    activeSphSlots: u32,
    split2Count:    u32,
    pad0:           u32,
    pad1:           u32,
    pad2:           u32,
    pad3:           u32,
    pad4:           u32,
    pad5:           u32,
    pad6:           u32,
}; // 64 B

struct IndirectArgs {
    expandX:   u32, expandY:   u32, expandZ:   u32, pad0: u32,
    radixX:    u32, radixY:    u32, radixZ:    u32, pad1: u32,
    histScanX: u32, histScanY: u32, histScanZ: u32, pad2: u32,
    rangeX:    u32, rangeY:    u32, rangeZ:    u32, pad3: u32,
}; // 64 B

// Exact 96-byte GPU -> CPU Asynchronous Readback Telemetry (6 x vec4, @ENG.CoarseFineSplit(2))
struct TelemetryOut {
    m0: vec4<f32>, // (simTime, topY, maxPen, maxUnitErr)
    m1: vec4<f32>, // (totalKE, minJR, ikRawPSq, ikClamped)
    m2: vec4<f32>, // (numMf, numCols, conflicts, zeroDrops)
    m3: vec4<f32>, // (ptCols, maxDeg, misRounds, jacDiv)
    m4: vec4<f32>, // (clampedPairs, sumTileLoads, maxTileLoad, nonEmptyTiles)
    m5: vec4<f32>, // (totTiles, actTriSlots, actSphSlots, split2Count)
}; // 96 B

// ==========================================================================
// Layer 1 (RatAlg) Kernels — ZERO sqrt, ZERO trig, ZERO mat*x*, ZERO atomic
// ==========================================================================
// Layer-1 RatAlg: Motor reversion M~
fn motor_rev(a: Motor) -> Motor {
    return Motor(
        vec4<f32>(a.q0.x, (-a.q0.y), (-a.q0.z), (-a.q0.w)),
        vec4<f32>((-a.q1.x), (-a.q1.y), (-a.q1.z), a.q1.w)
    );
}

// Layer-1 RatAlg: 16-basis derived PGA Motor product
fn motor_mul(a: Motor, b: Motor) -> Motor {
    return Motor(
        vec4<f32>(((((a.q0.x * b.q0.x) - (a.q0.w * b.q0.w)) - (a.q0.y * b.q0.y)) - (a.q0.z * b.q0.z)), ((((a.q0.w * b.q0.z) + (a.q0.x * b.q0.y)) + (a.q0.y * b.q0.x)) - (a.q0.z * b.q0.w)), ((((a.q0.x * b.q0.z) + (a.q0.y * b.q0.w)) + (a.q0.z * b.q0.x)) - (a.q0.w * b.q0.y)), ((((a.q0.w * b.q0.x) + (a.q0.x * b.q0.w)) + (a.q0.z * b.q0.y)) - (a.q0.y * b.q0.z))),
        vec4<f32>(((((((((a.q0.w * b.q1.y) + (a.q0.x * b.q1.x)) + (a.q1.x * b.q0.x)) + (a.q1.z * b.q0.z)) - (a.q0.y * b.q1.w)) - (a.q0.z * b.q1.z)) - (a.q1.w * b.q0.y)) - (a.q1.y * b.q0.w)), ((((((((a.q0.x * b.q1.y) + (a.q0.y * b.q1.z)) + (a.q1.x * b.q0.w)) + (a.q1.y * b.q0.x)) - (a.q0.w * b.q1.x)) - (a.q0.z * b.q1.w)) - (a.q1.w * b.q0.z)) - (a.q1.z * b.q0.y)), ((((((((a.q0.x * b.q1.z) + (a.q0.z * b.q1.x)) + (a.q1.y * b.q0.y)) + (a.q1.z * b.q0.x)) - (a.q0.w * b.q1.w)) - (a.q0.y * b.q1.y)) - (a.q1.w * b.q0.w)) - (a.q1.x * b.q0.z)), ((((((((a.q0.w * b.q1.z) + (a.q0.x * b.q1.w)) + (a.q0.y * b.q1.x)) + (a.q0.z * b.q1.y)) + (a.q1.w * b.q0.x)) + (a.q1.x * b.q0.y)) + (a.q1.y * b.q0.z)) + (a.q1.z * b.q0.w)))
    );
}

// Layer-1 RatAlg: Double-cover shortest-path guard align(M)
fn motor_align(a: Motor) -> Motor {
    let b0: bool = (a.q0.x < 0.0);
    let t1: f32 = select(a.q0.x, (-a.q0.x), b0);
    let t2: f32 = select(a.q0.y, (-a.q0.y), b0);
    let t3: f32 = select(a.q0.z, (-a.q0.z), b0);
    let t4: f32 = select(a.q0.w, (-a.q0.w), b0);
    let t5: f32 = select(a.q1.x, (-a.q1.x), b0);
    let t6: f32 = select(a.q1.y, (-a.q1.y), b0);
    let t7: f32 = select(a.q1.z, (-a.q1.z), b0);
    let t8: f32 = select(a.q1.w, (-a.q1.w), b0);
    return Motor(
        vec4<f32>(t1, t2, t3, t4),
        vec4<f32>(t5, t6, t7, t8)
    );
}

// Layer-1 RatAlg: Study norm M M~ = a + b I
fn study_norm(a: Motor) -> vec2<f32> {
    return vec2<f32>(((((a.q0.w * a.q0.w) + (a.q0.x * a.q0.x)) + (a.q0.y * a.q0.y)) + (a.q0.z * a.q0.z)), (2.0 * ((((a.q0.x * a.q1.w) - (a.q0.w * a.q1.z)) - (a.q0.y * a.q1.x)) - (a.q0.z * a.q1.y))));
}

// Layer-1 RatAlg: Exact rational unit Cayley map U(dB)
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

// Layer-1 RatAlg: Pure translation Motor 1 - (1/2) e0 t
fn make_translator(t: vec3<f32>) -> Motor {
    return Motor(
        vec4<f32>(1.0, 0.0, 0.0, 0.0),
        vec4<f32>((-(0.5 * t.x)), (-(0.5 * t.y)), (-(0.5 * t.z)), 0.0)
    );
}

// Layer-1 RatAlg: Sandwich action M P(p) M~ (zero 4x4 matrices)
fn unit_motor_apply_point(a: Motor, p: vec3<f32>) -> vec3<f32> {
    let t0: f32 = (((a.q1.x + (a.q0.z * p.z)) - (a.q0.w * p.y)) - (a.q0.x * p.x));
    let t1: f32 = ((((a.q0.x * p.y) + (a.q0.y * p.z)) - a.q1.y) - (a.q0.w * p.x));
    let t2: f32 = ((((a.q0.w * p.z) + (a.q0.y * p.x)) + (a.q0.z * p.y)) - a.q1.w);
    let t3: f32 = (((a.q1.z + (a.q0.y * p.y)) - (a.q0.x * p.z)) - (a.q0.z * p.x));
    return vec3<f32>((-((((((((a.q0.w * a.q1.y) + (a.q0.x * a.q1.x)) + (a.q0.x * t0)) + (a.q0.y * a.q1.w)) - (a.q0.w * t1)) - (a.q0.y * t2)) - (a.q0.z * a.q1.z)) - (a.q0.z * t3))), ((((((((a.q0.w * a.q1.x) + (a.q0.w * t0)) + (a.q0.x * t1)) + (a.q0.z * t2)) - (a.q0.x * a.q1.y)) - (a.q0.y * a.q1.z)) - (a.q0.y * t3)) - (a.q0.z * a.q1.w)), (-((((((((a.q0.w * a.q1.w) + (a.q0.x * a.q1.z)) + (a.q0.x * t3)) + (a.q0.y * t1)) + (a.q0.z * a.q1.x)) + (a.q0.z * t0)) - (a.q0.w * t2)) - (a.q0.y * a.q1.y))));
}

// Layer-1 RatAlg: Direction sandwich M D(v) M~
fn unit_motor_apply_dir(a: Motor, v: vec3<f32>) -> vec3<f32> {
    let t0: f32 = (((a.q0.z * v.z) - (a.q0.w * v.y)) - (a.q0.x * v.x));
    let t1: f32 = (((a.q0.x * v.y) + (a.q0.y * v.z)) - (a.q0.w * v.x));
    let t2: f32 = (((a.q0.w * v.z) + (a.q0.y * v.x)) + (a.q0.z * v.y));
    let t3: f32 = (((a.q0.y * v.y) - (a.q0.x * v.z)) - (a.q0.z * v.x));
    return vec3<f32>((-((((a.q0.x * t0) - (a.q0.w * t1)) - (a.q0.y * t2)) - (a.q0.z * t3))), ((((a.q0.w * t0) + (a.q0.x * t1)) + (a.q0.z * t2)) - (a.q0.y * t3)), (-((((a.q0.x * t3) + (a.q0.y * t1)) + (a.q0.z * t0)) - (a.q0.w * t2))));
}

// Layer-1 RatAlg: Unit Motor plane pushforward M Pi M~
fn pushforward_plane(a: Motor, pi: vec4<f32>) -> vec4<f32> {
    let t0: f32 = (((a.q0.x * pi.y) + (a.q0.y * pi.z)) - (a.q0.w * pi.x));
    let t1: f32 = (((a.q0.w * pi.y) + (a.q0.x * pi.x)) - (a.q0.z * pi.z));
    let t2: f32 = (((a.q0.w * pi.z) + (a.q0.y * pi.x)) + (a.q0.z * pi.y));
    let t3: f32 = (((a.q0.x * pi.z) + (a.q0.z * pi.x)) - (a.q0.y * pi.y));
    return vec4<f32>(((((a.q0.w * t0) + (a.q0.x * t1)) + (a.q0.y * t2)) - (a.q0.z * t3)), ((((a.q0.x * t0) + (a.q0.y * t3)) + (a.q0.z * t2)) - (a.q0.w * t1)), ((((a.q0.w * t2) + (a.q0.x * t3)) + (a.q0.z * t1)) - (a.q0.y * t0)), ((((((((a.q0.w * ((((a.q0.w * pi.w) + (a.q1.w * pi.z)) + (a.q1.x * pi.y)) - (a.q1.y * pi.x))) + (a.q0.x * ((((a.q0.x * pi.w) + (a.q1.x * pi.x)) + (a.q1.y * pi.y)) + (a.q1.z * pi.z)))) + (a.q0.y * ((((a.q0.y * pi.w) + (a.q1.w * pi.x)) + (a.q1.y * pi.z)) - (a.q1.z * pi.y)))) + (a.q1.w * t2)) + (a.q1.x * t1)) + (a.q1.y * t0)) + (a.q1.z * t3)) - (a.q0.z * ((((a.q1.x * pi.z) - (a.q0.z * pi.w)) - (a.q1.w * pi.y)) - (a.q1.z * pi.x)))));
}

// Layer-1 RatAlg: Signed plane-point join (Pi v P(p))_0
fn plane_join_point(pi: vec4<f32>, p: vec3<f32>) -> f32 {
    return (((pi.w + (p.x * pi.x)) + (p.y * pi.y)) + (p.z * pi.z));
}

// Layer-1 RatAlg: Vertex-order-normalized @PGA.ClipEdge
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

// Layer-1 RatAlg: Shared-edge near-plane clip (@RST.ClipTwoSlot)
fn clip_edge_near(zNear: f32, pa: vec3<f32>, pb: vec3<f32>) -> vec3<f32> {
    let b0: bool = ((pb.x < pa.x) || ((pb.x == pa.x) && ((pb.y < pa.y) || ((pb.y == pa.y) && (pb.z < pa.z)))));
    let t1: f32 = select(pb.z, pa.z, b0);
    let t2: f32 = (t1 - zNear);
    let t3: f32 = select(pa.z, pb.z, b0);
    let t4: f32 = (t3 - zNear);
    let t5: f32 = (1.0 / (t2 + (-t4)));
    let t6: f32 = (t2 * t5);
    let t7: f32 = select(pa.x, pb.x, b0);
    let t8: f32 = (t4 * t5);
    let t9: f32 = select(pb.x, pa.x, b0);
    let t10: f32 = select(pa.y, pb.y, b0);
    let t11: f32 = select(pb.y, pa.y, b0);
    return vec3<f32>(((t6 * t7) - (t8 * t9)), ((t6 * t10) - (t8 * t11)), ((t6 * t3) - (t8 * t1)));
}

// Layer-1 RatAlg: Matrix-free perspective projection (@PGA.ProjAABB)
fn proj_image_point(focal: f32, p: vec3<f32>) -> vec2<f32> {
    let t0: f32 = (1.0 / p.z);
    return vec2<f32>(((focal * p.x) * t0), ((focal * p.y) * t0));
}

// Layer-1 RatAlg: Signed 6x tetrahedron volume V_tet
fn tetra_vol(p0: vec3<f32>, p1: vec3<f32>, p2: vec3<f32>) -> f32 {
    return (((p2.y * ((p0.z * p1.x) - (p0.x * p1.z))) - (p2.x * ((p0.z * p1.y) - (p0.y * p1.z)))) - (p2.z * ((p0.y * p1.x) - (p0.x * p1.y))));
}

// Layer-1 RatAlg: Vertex-order-normalized edge plane Pi_ij
fn edge_plane_ordered(pa: vec3<f32>, pb: vec3<f32>) -> vec4<f32> {
    let b0: bool = ((pb.x < pa.x) || ((pb.x == pa.x) && ((pb.y < pa.y) || ((pb.y == pa.y) && (pb.z < pa.z)))));
    let t1: f32 = select(pb.y, pa.y, b0);
    let t2: f32 = select(pa.z, pb.z, b0);
    let t3: f32 = select(pb.z, pa.z, b0);
    let t4: f32 = select(pa.y, pb.y, b0);
    let t5: f32 = ((t1 * t2) - (t3 * t4));
    let t6: f32 = select((-t5), t5, b0);
    let t7: f32 = select(pb.x, pa.x, b0);
    let t8: f32 = select(pa.x, pb.x, b0);
    let t9: f32 = ((t7 * t2) - (t3 * t8));
    let t10: f32 = select(t9, (-t9), b0);
    let t11: f32 = ((t7 * t4) - (t1 * t8));
    let t12: f32 = select((-t11), t11, b0);
    return vec4<f32>(t6, t10, t12, 0.0);
}

// Layer-1 RatAlg: Image-plane edge coefficients
fn edge_coeffs_img(focal: f32, pi: vec4<f32>) -> vec3<f32> {
    return vec3<f32>(pi.x, pi.y, (pi.w + (focal * pi.z)));
}

// Layer-1 RatAlg: Order-pinned (@pinnedAddR@) pixel edge coeffs
fn edge_coeffs_to_pixel(ec: vec3<f32>, sPx: f32, u0: f32, v0: f32) -> vec3<f32> {
    return vec3<f32>((ec.x * sPx), (ec.y * sPx), (((ec.x * u0) + (ec.y * v0)) + ec.z));
}

// Layer-1 RatAlg: Bitwise-antisymmetric 2x2 subsample edge evaluator
fn eval_edge_pinned_2x2(ec: vec3<f32>, xc: f32, yc: f32) -> vec4<f32> {
    let t0: f32 = (((ec.x * xc) + (ec.y * yc)) + ec.z);
    let t1: f32 = (0.25 * ec.x);
    let t2: f32 = (t0 + (-t1));
    let t3: f32 = (0.25 * ec.y);
    let t4: f32 = (-t3);
    let t5: f32 = (t0 + t1);
    return vec4<f32>((t2 + t4), (t5 + t4), (t2 + t3), (t5 + t3));
}

// Layer-1 RatAlg: Exact Top-Left shared-edge rule
fn inside_top_left(e: f32, a: f32, b: f32) -> bool {
    return ((e > 0.0) || ((e == 0.0) && ((a > 0.0) || ((a == 0.0) && (b > 0.0)))));
}

// Layer-1 RatAlg: 2-blade PGA line l = P(p) v D(v)
fn make_ray_line(p: vec3<f32>, v: vec3<f32>) -> Bivector {
    return Bivector(
        vec3<f32>(v.x, v.y, v.z),
        vec3<f32>(((p.y * v.z) - (p.z * v.y)), (-((p.x * v.z) - (p.z * v.x))), ((p.x * v.y) - (p.y * v.x)))
    );
}

// Layer-1 RatAlg: Oriented finite ray pair (l, P_0)
fn make_ray_pair(p0: vec3<f32>, d: vec3<f32>) -> RayPair {
    return RayPair(
        Bivector(vec3<f32>(d.x, d.y, d.z), vec3<f32>(((d.z * p0.y) - (d.y * p0.z)), (-((d.z * p0.x) - (d.x * p0.z))), ((d.y * p0.x) - (d.x * p0.y)))),
        vec3<f32>(p0.x, p0.y, p0.z),
        0.0
    );
}

// Layer-1 RatAlg: Line pullback M~ l M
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

// Layer-1 RatAlg: Shadow ray pullback M~ (l, P_0) M
fn unit_motor_pullback_ray(a: Motor, r: RayPair) -> RayPair {
    let t0: f32 = (((a.q0.y * r.line.e.z) - (a.q0.w * r.line.e.x)) - (a.q0.x * r.line.e.y));
    let t1: f32 = (((a.q0.x * r.line.e.x) + (a.q0.z * r.line.e.z)) - (a.q0.w * r.line.e.y));
    let t2: f32 = (((a.q0.w * r.line.e.z) + (a.q0.y * r.line.e.x)) + (a.q0.z * r.line.e.y));
    let t3: f32 = (((a.q0.x * r.line.e.z) + (a.q0.y * r.line.e.y)) - (a.q0.z * r.line.e.x));
    let t4: f32 = ((((((a.q0.x * r.line.i.x) + (a.q0.z * r.line.i.z)) + (a.q1.y * r.line.e.z)) - (a.q0.w * r.line.i.y)) - (a.q1.w * r.line.e.x)) - (a.q1.z * r.line.e.y));
    let t5: f32 = ((((((a.q0.w * r.line.i.z) + (a.q0.y * r.line.i.x)) + (a.q0.z * r.line.i.y)) + (a.q1.x * r.line.e.x)) + (a.q1.y * r.line.e.y)) + (a.q1.z * r.line.e.z));
    let t6: f32 = ((((((a.q0.x * r.line.i.z) + (a.q0.y * r.line.i.y)) + (a.q1.x * r.line.e.y)) - (a.q0.z * r.line.i.x)) - (a.q1.w * r.line.e.z)) - (a.q1.y * r.line.e.x));
    let t7: f32 = ((((((a.q0.w * r.line.i.x) + (a.q0.x * r.line.i.y)) + (a.q1.z * r.line.e.x)) - (a.q0.y * r.line.i.z)) - (a.q1.w * r.line.e.y)) - (a.q1.x * r.line.e.z));
    let t8: f32 = (((a.q1.y + (a.q0.w * r.origin.x)) + (a.q0.x * r.origin.y)) - (a.q0.y * r.origin.z));
    let t9: f32 = ((((a.q0.w * r.origin.y) - a.q1.x) - (a.q0.x * r.origin.x)) - (a.q0.z * r.origin.z));
    let t10: f32 = ((((a.q0.z * r.origin.x) - a.q1.z) - (a.q0.x * r.origin.z)) - (a.q0.y * r.origin.y));
    let t11: f32 = (((a.q1.w + (a.q0.w * r.origin.z)) + (a.q0.y * r.origin.x)) + (a.q0.z * r.origin.y));
    return RayPair(
        Bivector(vec3<f32>(((((a.q0.w * t0) + (a.q0.x * t1)) + (a.q0.y * t2)) + (a.q0.z * t3)), (-((((a.q0.x * t0) + (a.q0.y * t3)) - (a.q0.w * t1)) - (a.q0.z * t2))), ((((a.q0.w * t2) + (a.q0.x * t3)) - (a.q0.y * t0)) - (a.q0.z * t1))), vec3<f32>(((((((((a.q0.x * t4) + (a.q0.y * t5)) + (a.q0.z * t6)) + (a.q1.x * t2)) + (a.q1.y * t3)) + (a.q1.z * t0)) - (a.q0.w * t7)) - (a.q1.w * t1)), ((((((((a.q0.w * t4) + (a.q0.x * t7)) + (a.q0.z * t5)) + (a.q1.w * t0)) + (a.q1.y * t2)) + (a.q1.z * t1)) - (a.q0.y * t6)) - (a.q1.x * t3)), ((((((((a.q0.w * t5) + (a.q0.x * t6)) + (a.q0.y * t7)) + (a.q1.z * t2)) - (a.q0.z * t4)) - (a.q1.w * t3)) - (a.q1.x * t0)) - (a.q1.y * t1)))),
        vec3<f32>((-((((((((a.q0.w * a.q1.y) + (a.q0.w * t8)) + (a.q0.x * t9)) + (a.q0.z * t10)) - (a.q0.x * a.q1.x)) - (a.q0.y * a.q1.w)) - (a.q0.y * t11)) - (a.q0.z * a.q1.z))), ((((((((a.q0.w * a.q1.x) + (a.q0.x * a.q1.y)) + (a.q0.x * t8)) + (a.q0.y * t10)) + (a.q0.z * a.q1.w)) + (a.q0.z * t11)) - (a.q0.w * t9)) - (a.q0.y * a.q1.z)), (-((((((((a.q0.x * t10) + (a.q0.z * a.q1.x)) - (a.q0.w * a.q1.w)) - (a.q0.w * t11)) - (a.q0.x * a.q1.z)) - (a.q0.y * a.q1.y)) - (a.q0.y * t8)) - (a.q0.z * t9)))),
        0.0
    );
}

// Layer-1 RatAlg: Rational AABB slab intersection (hit01, tEnter, tExit)
fn ray_slab_intersect(r: RayPair, bMin: vec3<f32>, bMax: vec3<f32>, tMin: f32, tMax: f32) -> vec3<f32> {
    let b0: bool = (r.line.e.x == 0.0);
    let b1: bool = (r.line.e.y == 0.0);
    let b2: bool = (r.line.e.z == 0.0);
    let t3: f32 = select(r.line.e.x, 1.0, b0);
    let t4: f32 = (1.0 / t3);
    let t5: f32 = ((bMin.x - r.origin.x) * t4);
    let t6: f32 = ((bMax.x - r.origin.x) * t4);
    let t7: f32 = select(t6, t5, (t5 <= t6));
    let t8: f32 = select(t7, tMin, b0);
    let t9: f32 = select(r.line.e.y, 1.0, b1);
    let t10: f32 = (1.0 / t9);
    let t11: f32 = ((bMin.y - r.origin.y) * t10);
    let t12: f32 = ((bMax.y - r.origin.y) * t10);
    let t13: f32 = select(t12, t11, (t11 <= t12));
    let t14: f32 = select(t13, tMin, b1);
    let t15: f32 = select(r.line.e.z, 1.0, b2);
    let t16: f32 = (1.0 / t15);
    let t17: f32 = ((bMin.z - r.origin.z) * t16);
    let t18: f32 = ((bMax.z - r.origin.z) * t16);
    let t19: f32 = select(t18, t17, (t17 <= t18));
    let t20: f32 = select(t19, tMin, b2);
    let t21: f32 = select(t20, t14, (t14 >= t20));
    let t22: f32 = select(t21, t8, (t8 >= t21));
    let t23: f32 = select(t22, tMin, (tMin >= t22));
    let t24: f32 = select(t6, t5, (t5 >= t6));
    let t25: f32 = select(t24, tMax, b0);
    let t26: f32 = select(t12, t11, (t11 >= t12));
    let t27: f32 = select(t26, tMax, b1);
    let t28: f32 = select(t18, t17, (t17 >= t18));
    let t29: f32 = select(t28, tMax, b2);
    let t30: f32 = select(t29, t27, (t27 <= t29));
    let t31: f32 = select(t30, t25, (t25 <= t30));
    let t32: f32 = select(t31, tMax, (tMax <= t31));
    let t33: f32 = select(0.0, 1.0, ((((!b0) || ((r.origin.x >= bMin.x) && (r.origin.x <= bMax.x))) && (((!b1) || ((r.origin.y >= bMin.y) && (r.origin.y <= bMax.y))) && ((!b2) || ((r.origin.z >= bMin.z) && (r.origin.z <= bMax.z))))) && (t23 <= t32)));
    return vec3<f32>(t33, t23, t32);
}

// Layer-1 RatAlg: Exact rational 3-axis OBB support radius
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

// Layer-1 RatAlg: Regressive bivector pairing <a, b>
fn dual_pairing(a: Bivector, b: Bivector) -> f32 {
    return ((((((a.e.x * b.i.x) + (a.e.y * b.i.y)) + (a.e.z * b.i.z)) + (a.i.x * b.e.x)) + (a.i.y * b.e.y)) + (a.i.z * b.e.z));
}

// Layer-1 RatAlg: Unified dynamic/static inverse inertia I_body^{-1}(l)
fn apply_inv_inertia_inv(invIner: vec4<f32>, b: Bivector) -> Bivector {
    return Bivector(
        vec3<f32>((b.i.x * invIner.y), (b.i.y * invIner.z), (b.i.z * invIner.w)),
        vec3<f32>((b.e.x * invIner.x), (b.e.y * invIner.x), (b.e.z * invIner.x))
    );
}

// Layer-1 RatAlg: Rigid-body kinetic energy (1/2) <B, I_body(B)>
fn kinetic_energy_b(iner: vec4<f32>, b: Bivector) -> f32 {
    return (0.5 * ((((((b.e.x * (b.e.x * iner.y)) + (b.e.y * (b.e.y * iner.z))) + (b.e.z * (b.e.z * iner.w))) + (b.i.x * (b.i.x * iner.x))) + (b.i.y * (b.i.y * iner.x))) + (b.i.z * (b.i.z * iner.x))));
}

// Layer-1 RatAlg: World point velocity M (v + w x r) M~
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

// Layer-1 RatAlg: Catto 1-step Newton implicit gyro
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

// Layer-1 RatAlg: Two-body speculative gap g(M_A, M_B)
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

// Layer-1 RatAlg: Effective inverse mass w = <I^{-1}(l), l>
fn effective_inv_mass_inv(invIner: vec4<f32>, b: Bivector) -> f32 {
    return ((((((b.e.x * (b.e.x * invIner.x)) + (b.e.y * (b.e.y * invIner.x))) + (b.e.z * (b.e.z * invIner.x))) + (b.i.x * (b.i.x * invIner.y))) + (b.i.y * (b.i.y * invIner.z))) + (b.i.z * (b.i.z * invIner.w)));
}

// Layer-1 RatAlg: Unilateral normal XPBD update (lamNew, dLam)
fn xpbd_normal_delta(g: f32, lamOld: f32, wA: f32, wB: f32, alphaT: f32) -> vec2<f32> {
    let t0: f32 = ((-(g + (alphaT * lamOld))) / ((alphaT + wA) + wB));
    let t1: f32 = (lamOld + t0);
    let t2: f32 = select(t1, 0.0, (0.0 >= t1));
    return vec2<f32>(t2, (t2 - lamOld));
}

// Layer-1 RatAlg: Gated one-sided non-negative restitution j_n >= 0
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

// Layer-1 RatAlg: Schlick Fresnel F_Sch
fn fresnel_schlick(mu: f32, f0: f32) -> f32 {
    let t0: f32 = select(mu, 0.0, (0.0 >= mu));
    let t1: f32 = select(t0, 1.0, (1.0 <= t0));
    let t2: f32 = (1.0 - t1);
    let t3: f32 = (t2 * t2);
    return (f0 + ((1.0 - f0) * (t2 * (t3 * t3))));
}

// Layer-1 RatAlg: Reinhard tone mapping
fn reinhard_tone(x: f32) -> f32 {
    let t0: f32 = select(x, 0.0, (0.0 >= x));
    let t1: f32 = (t0 / (1.0 + t0));
    return t1;
}


// ==========================================================================
// Layer 2 (RealAlg) Kernels — sqrt ONLY, ZERO trig, ZERO mat*x*, ZERO atomic
// ==========================================================================
// Layer-2 RealAlg: Exact Study projection & Spin(3,0,1) unit cleanup (@NSA.UnlockSpin)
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

// Layer-2 RealAlg: Singularity-free Shepperd basis -> Spin(3,0,1) Motor (zero trig/mat4x4)
fn basis_to_motor(pos: vec3<f32>, ux: vec3<f32>, uy: vec3<f32>, uz: vec3<f32>) -> Motor {
    let b0: bool = (((ux.x + uy.y) + uz.z) > 0.0);
    let b1: bool = ((ux.x >= uy.y) && (ux.x >= uz.z));
    let b2: bool = (uy.y >= uz.z);
    let t3: f32 = (ux.y - uy.x);
    let t4: f32 = (((1.0 + uz.z) - ux.x) - uy.y);
    let t5: f32 = select(t4, 1.00000000e-12, (1.00000000e-12 >= t4));
    let t6: f32 = select(t5, 0.0, (0.0 >= t5));
    let t7: f32 = sqrt(t6);
    let t8: f32 = (1.0 / (2.0 * t7));
    let t9: f32 = (uz.x - ux.z);
    let t10: f32 = (((1.0 + uy.y) - ux.x) - uz.z);
    let t11: f32 = select(t10, 1.00000000e-12, (1.00000000e-12 >= t10));
    let t12: f32 = select(t11, 0.0, (0.0 >= t11));
    let t13: f32 = sqrt(t12);
    let t14: f32 = (1.0 / (2.0 * t13));
    let t15: f32 = select((t3 * t8), (t9 * t14), b2);
    let t16: f32 = (uy.z - uz.y);
    let t17: f32 = (1.0 + ux.x);
    let t18: f32 = ((t17 - uy.y) - uz.z);
    let t19: f32 = select(t18, 1.00000000e-12, (1.00000000e-12 >= t18));
    let t20: f32 = select(t19, 0.0, (0.0 >= t19));
    let t21: f32 = sqrt(t20);
    let t22: f32 = (1.0 / (2.0 * t21));
    let t23: f32 = select(t15, (t16 * t22), b1);
    let t24: f32 = ((t17 + uy.y) + uz.z);
    let t25: f32 = select(t24, 1.00000000e-12, (1.00000000e-12 >= t24));
    let t26: f32 = select(t25, 0.0, (0.0 >= t25));
    let t27: f32 = sqrt(t26);
    let t28: f32 = select(t23, (0.5 * t27), b0);
    let t29: f32 = (uy.z + uz.y);
    let t30: f32 = select((0.5 * t7), (t29 * t14), b2);
    let t31: f32 = (ux.z + uz.x);
    let t32: f32 = select(t30, (t31 * t22), b1);
    let t33: f32 = (1.0 / (2.0 * t27));
    let t34: f32 = select(t32, (t3 * t33), b0);
    let t35: f32 = (ux.y + uy.x);
    let t36: f32 = select((t31 * t8), (t35 * t14), b2);
    let t37: f32 = select(t36, (0.5 * t21), b1);
    let t38: f32 = select(t37, (t16 * t33), b0);
    let t39: f32 = select((t29 * t8), (0.5 * t13), b2);
    let t40: f32 = select(t39, (t35 * t22), b1);
    let t41: f32 = select(t40, (t9 * t33), b0);
    let t42: f32 = sqrt(((((t28 * t28) + (t34 * t34)) + (t38 * t38)) + (t41 * t41)));
    let t43: f32 = (1.0 / t42);
    let t44: f32 = (t43 * t28);
    let t45: f32 = (t43 * t38);
    let t46: f32 = (t43 * t41);
    let t47: f32 = (t43 * t34);
    let t48: f32 = (0.5 * pos.z);
    let t49: f32 = (0.5 * pos.x);
    let t50: f32 = (0.5 * pos.y);
    return Motor(
        vec4<f32>(t44, (-t45), (-t46), (-t47)),
        vec4<f32>((((t48 * t46) - (t49 * t44)) - (t50 * t47)), (((t49 * t47) - (t50 * t44)) - (t48 * t45)), (((t50 * t45) - (t49 * t46)) - (t48 * t44)), (((t49 * t45) + (t50 * t46)) + (t48 * t47)))
    );
}

// Layer-2 RealAlg: 32-basis closed-form 2-link CGA-IK + unreachable clamp (@NSA.CGA2LinkIK)
fn cga_ik_solve_3d(c2Rel: vec3<f32>, l1: f32, l2: f32, n: vec3<f32>, uFallback: vec3<f32>) -> IKResult {
    let t0: f32 = (((c2Rel.x * c2Rel.x) + (c2Rel.y * c2Rel.y)) + (c2Rel.z * c2Rel.z));
    let b1: bool = (t0 < 1.00000000e-6);
    let t2: f32 = (l1 * l1);
    let t3: f32 = (0.5 * t2);
    let t4: f32 = (0.5 + t3);
    let t5: f32 = select(c2Rel.x, (0.001 * uFallback.x), b1);
    let t6: f32 = (t4 * t5);
    let t7: f32 = (n.z * t6);
    let t8: f32 = (0.5 - t3);
    let t9: f32 = (t8 * t5);
    let t10: f32 = (n.z * t9);
    let t11: f32 = select(c2Rel.z, (0.001 * uFallback.z), b1);
    let t12: f32 = (t4 * t11);
    let t13: f32 = (n.x * t12);
    let t14: f32 = (t8 * t11);
    let t15: f32 = (n.x * t14);
    let t16: f32 = (((t7 + t10) - t13) - t15);
    let t17: f32 = select(c2Rel.y, (0.001 * uFallback.y), b1);
    let t18: f32 = (0.5 * (((t5 * t5) + (t17 * t17)) + (t11 * t11)));
    let t19: f32 = (l2 * l2);
    let t20: f32 = (0.5 * t19);
    let t21: f32 = ((t4 * ((0.5 + t18) - t20)) + (t8 * ((t18 - 0.5) - t20)));
    let t22: f32 = (n.z * t21);
    let t23: f32 = (t4 * t17);
    let t24: f32 = (n.x * t23);
    let t25: f32 = (t8 * t17);
    let t26: f32 = (n.x * t25);
    let t27: f32 = (n.y * t6);
    let t28: f32 = (n.y * t9);
    let t29: f32 = (((t24 + t26) - t27) - t28);
    let t30: f32 = (n.y * t21);
    let t31: f32 = (n.y * t12);
    let t32: f32 = (n.y * t14);
    let t33: f32 = (n.z * t23);
    let t34: f32 = (n.z * t25);
    let t35: f32 = (((t31 + t32) - t33) - t34);
    let t36: f32 = (1.0 / (((t29 * t29) + (t35 * t35)) + (t16 * t16)));
    let t37: f32 = (((t16 * t22) - (t29 * t30)) * t36);
    let t38: f32 = select(t37, 0.0, b1);
    let t39: f32 = (n.x * t21);
    let t40: f32 = (((t29 * t39) - (t35 * t22)) * t36);
    let t41: f32 = select(t40, 0.0, b1);
    let t42: f32 = (((t35 * t30) - (t16 * t39)) * t36);
    let t43: f32 = select(t42, 0.0, b1);
    let t44: f32 = (t24 - t27);
    let t45: f32 = (t13 - t7);
    let t46: f32 = (t31 - t33);
    let t47: f32 = (t28 - t26);
    let t48: f32 = (t10 - t15);
    let t49: f32 = (t34 - t32);
    let t50: f32 = (((((((((t44 * t44) + (t45 * t45)) + (t46 * t46)) - (t47 * t47)) - (t48 * t48)) - (t49 * t49)) - (t39 * t39)) - (t30 * t30)) - (t22 * t22));
    let t51: f32 = (t2 - t19);
    let t52: f32 = select(t50, (-(0.25 * ((((n.x * n.x) + (n.y * n.y)) + (n.z * n.z)) * (t51 * t51)))), b1);
    let b53: bool = (t52 < 0.0);
    let b54: bool = (b53 || b1);
    let t55: f32 = select(t0, 1.0, b1);
    let t56: f32 = sqrt(t55);
    let t57: f32 = (1.0 / t56);
    let t58: f32 = select((c2Rel.x * t57), uFallback.x, b1);
    let t59: f32 = (l1 + l2);
    let b60: bool = (t0 > (t59 * t59));
    let t61: f32 = (l1 - l2);
    let t62: f32 = select(t61, (-t61), (t61 < 0.0));
    let t63: f32 = select(t62, t59, b60);
    let t64: f32 = select(c2Rel.x, (t58 * t63), b54);
    let t65: f32 = select((c2Rel.y * t57), uFallback.y, b1);
    let t66: f32 = select(c2Rel.y, (t65 * t63), b54);
    let t67: f32 = select((c2Rel.z * t57), uFallback.z, b1);
    let t68: f32 = select(c2Rel.z, (t67 * t63), b54);
    let t69: f32 = select(0.0, 1.0, b53);
    let t70: f32 = select(t50, 0.0, (0.0 >= t50));
    let t71: f32 = sqrt(t70);
    let t72: f32 = (t36 * t71);
    let t73: f32 = (t35 * t72);
    let t74: f32 = select(l1, (-l1), ((!b60) && (l1 < l2)));
    let t75: f32 = (t58 * t74);
    let t76: f32 = select((t37 - t73), t75, b54);
    let t77: f32 = (t16 * t72);
    let t78: f32 = (t65 * t74);
    let t79: f32 = select((t40 - t77), t78, b54);
    let t80: f32 = (t29 * t72);
    let t81: f32 = (t67 * t74);
    let t82: f32 = select((t42 - t80), t81, b54);
    let t83: f32 = (((t29 * t45) + (t16 * t44)) * t36);
    let t84: f32 = (((t35 * t45) + (t16 * t46)) * t36);
    let t85: f32 = ((((t29 * t47) + (t35 * t49)) - (t16 * t48)) * t36);
    let t86: f32 = (((t29 * t46) - (t35 * t44)) * t36);
    let t87: f32 = ((((t29 * t22) + (t35 * t39)) + (t16 * t30)) * t36);
    let t88: f32 = (((t29 * t48) + (t16 * t47)) * t36);
    let t89: f32 = (((t35 * t48) + (t16 * t49)) * t36);
    let t90: f32 = ((((t29 * t44) + (t35 * t46)) - (t16 * t45)) * t36);
    let t91: f32 = (((t29 * t49) - (t35 * t47)) * t36);
    let t92: f32 = select((-((((((((((((t83 * t83) + (t84 * t84)) + (t85 * t85)) + (t86 * t86)) + (t40 * t40)) + (t42 * t42)) + (t37 * t37)) - (t87 * t87)) - (t88 * t88)) - (t89 * t89)) - (t90 * t90)) - (t91 * t91))), 0.0, b1);
    let t93: f32 = select((t73 + t37), t75, b54);
    let t94: f32 = select((t77 + t40), t78, b54);
    let t95: f32 = select((t80 + t42), t81, b54);
    return IKResult(
        vec4<f32>(t38, t41, t43, t52),
        vec4<f32>(t64, t66, t68, t69),
        vec4<f32>(t76, t79, t82, t92),
        vec4<f32>(t93, t94, t95, 0.0)
    );
}

// Layer-2 RealAlg: Exact CGA sphere tangent-cone screen AABB (@RST.CGAPrimitive(1))
fn cga_sphere_tangent_aabb(focal: f32, c: vec3<f32>, r: f32) -> vec4<f32> {
    let t0: f32 = (c.x * c.z);
    let t1: f32 = (c.z * c.z);
    let t2: f32 = (r * r);
    let t3: f32 = (((c.x * c.x) + t1) - t2);
    let t4: f32 = select(t3, 0.0, (0.0 >= t3));
    let t5: f32 = sqrt(t4);
    let t6: f32 = (r * t5);
    let t7: f32 = (1.0 / (t1 - t2));
    let t8: f32 = (c.y * c.z);
    let t9: f32 = (((c.y * c.y) + t1) - t2);
    let t10: f32 = select(t9, 0.0, (0.0 >= t9));
    let t11: f32 = sqrt(t10);
    let t12: f32 = (r * t11);
    return vec4<f32>((focal * ((t0 - t6) * t7)), (focal * ((t8 - t12) * t7)), (focal * ((t0 + t6) * t7)), (focal * ((t8 + t12) * t7)));
}

// Layer-2 RealAlg: Analytic CGA sphere camera hit on shared Reverse-Z scale (@RST.CGAPrimitive(2))
fn cga_sphere_ray_hit(c: vec3<f32>, r: f32, d: vec3<f32>, zNear: f32) -> vec4<f32> {
    let t0: f32 = (((c.x * d.x) + (c.y * d.y)) + (c.z * d.z));
    let t1: f32 = (((d.x * d.x) + (d.y * d.y)) + (d.z * d.z));
    let t2: f32 = ((t0 * t0) - (t1 * ((((c.x * c.x) + (c.y * c.y)) + (c.z * c.z)) - (r * r))));
    let t3: f32 = select(t2, 0.0, (0.0 >= t2));
    let t4: f32 = sqrt(t3);
    let t5: f32 = ((t0 - t4) / t1);
    let b6: bool = ((t2 >= 0.0) && ((t5 > 0.0) && ((d.z * t5) >= zNear)));
    let t7: f32 = select(0.0, 1.0, b6);
    let t8: f32 = select(1.0, t5, b6);
    let t9: f32 = (1.0 / t8);
    let t10: f32 = select(0.0, t9, b6);
    return vec4<f32>(t7, t5, t10, 0.0);
}

// Layer-2 RealAlg: Local BLAS analytic CGA sphere shadow ray hit (@CGA.RaySphere)
fn cga_sphere_shadow_hit(r: RayPair, rad: f32, tMin: f32, tMax: f32) -> bool {
    let t0: f32 = (((r.line.e.x * r.line.e.x) + (r.line.e.y * r.line.e.y)) + (r.line.e.z * r.line.e.z));
    let b1: bool = (t0 > 0.0);
    let t2: f32 = (r.line.e.x * r.origin.x);
    let t3: f32 = (r.line.e.y * r.origin.y);
    let t4: f32 = (r.line.e.z * r.origin.z);
    let t5: f32 = ((t2 + t3) + t4);
    let t6: f32 = ((t5 * t5) - (t0 * ((((r.origin.x * r.origin.x) + (r.origin.y * r.origin.y)) + (r.origin.z * r.origin.z)) - (rad * rad))));
    let t7: f32 = select(t6, 0.0, (0.0 >= t6));
    let t8: f32 = sqrt(t7);
    let t9: f32 = select(1.0, t0, b1);
    let t10: f32 = (1.0 / t9);
    let t11: f32 = (-((t5 + t8) * t10));
    let t12: f32 = ((((t8 - t2) - t3) - t4) * t10);
    return (b1 && ((t6 >= 0.0) && (((t11 >= tMin) && (t11 <= tMax)) || ((t12 >= tMin) && (t12 <= tMax)))));
}

// Layer-2 RealAlg: Smith masking G_1
fn smith_g1_ggx(alpha: f32, ndw: f32) -> f32 {
    let t0: f32 = select(ndw, 0.0, (0.0 >= ndw));
    let t1: f32 = (t0 * t0);
    let t2: f32 = sqrt((((1.0 - t1) * (alpha * alpha)) + t1));
    let t3: f32 = (t2 + t0);
    let t4: f32 = select(1.00000000e-7, t3, (t3 >= 1.00000000e-7));
    let t5: f32 = ((2.0 * t0) / t4);
    let t6: f32 = select(0.0, t5, (ndw > 0.0));
    return t6;
}

// Layer-2 RealAlg: Singularity-free Heitz visibility V_GGX
fn ggx_vis(alpha: f32, ndi: f32, ndo: f32) -> f32 {
    let t0: f32 = select(ndi, 0.0, (0.0 >= ndi));
    let t1: f32 = (t0 * t0);
    let t2: f32 = (alpha * alpha);
    let t3: f32 = sqrt((((1.0 - t1) * t2) + t1));
    let t4: f32 = select(ndo, 0.0, (0.0 >= ndo));
    let t5: f32 = (t4 * t4);
    let t6: f32 = sqrt((((1.0 - t5) * t2) + t5));
    let t7: f32 = ((t3 * t4) + (t6 * t0));
    let t8: f32 = select(1.00000000e-7, t7, (t7 >= 1.00000000e-7));
    let t9: f32 = (0.5 / t8);
    let t10: f32 = select(0.0, t9, ((ndi > 0.0) && (ndo > 0.0)));
    return t10;
}


// ==========================================================================
// Layer 3 (TransAlg) Kernels — ZERO mat*x*, ZERO atomic
// ==========================================================================
// Layer-3 TransAlg: Closed-form Spin(3,0,1) exponential (@LIE.MotorExp)
fn motor_exp(a: Bivector) -> Motor {
    let t0: f32 = (((a.e.x * a.e.x) + (a.e.y * a.e.y)) + (a.e.z * a.e.z));
    let t1: f32 = select(t0, 0.0, (0.0 >= t0));
    let t2: f32 = sqrt(t1);
    let t3: f32 = cos(t2);
    let b4: bool = (t0 < 0.01);
    let t5: f32 = sin(t2);
    let t6: f32 = select(t2, 1.0, b4);
    let t7: f32 = (t5 / t6);
    let t8: f32 = select(t7, (1.0 - (t0 * (0.166666667 - (t0 * (0.00833333333 - (t0 * (0.000198412698 - (2.75573192e-6 * t0)))))))), b4);
    let t9: f32 = (0.5 * (((2.0 * (a.e.x * a.i.x)) + (2.0 * (a.e.y * a.i.y))) + (2.0 * (a.e.z * a.i.z))));
    let t10: f32 = select(t0, 1.0, b4);
    let t11: f32 = ((t7 - t3) / t10);
    let t12: f32 = select(t11, (0.333333333 - (t0 * (0.0333333333 - (t0 * (0.00119047619 - (t0 * (0.0000220458554 - (2.50521084e-7 * t0)))))))), b4);
    let t13: f32 = (t9 * t12);
    return Motor(
        vec4<f32>(t3, (a.e.x * t8), (a.e.y * t8), (a.e.z * t8)),
        vec4<f32>(((a.i.x * t8) - (a.e.x * t13)), ((a.i.y * t8) - (a.e.y * t13)), ((a.i.z * t8) - (a.e.z * t13)), (t9 * t8))
    );
}

// Layer-3 TransAlg: Singularity-free principal Motor logarithm (@LIE.MotorLogDef)
fn motor_log(m: Motor) -> Bivector {
    let t0: f32 = (((m.q0.w * m.q0.w) + (m.q0.y * m.q0.y)) + (m.q0.z * m.q0.z));
    let b1: bool = ((t0 < 0.01) && (m.q0.x > 0.0));
    let t2: f32 = select(t0, 0.0, (0.0 >= t0));
    let t3: f32 = sqrt(t2);
    let t4: f32 = select(1.00000000e-7, t3, (t3 >= 1.00000000e-7));
    let t5: f32 = select(t4, 1.0, b1);
    let t6: f32 = select(t5, 0.0, b1);
    let t7: f32 = select(m.q0.x, 1.0, b1);
    let t8: f32 = atan2(t6, t7);
    let t9: f32 = (t8 / t5);
    let t10: f32 = select(t9, (1.0 + ((0.166666667 + ((0.075 + ((0.0446428571 + ((0.0303819444 + (0.0223721591 * t0)) * t0)) * t0)) * t0)) * t0)), b1);
    let t11: f32 = select(1.00000000e-10, t0, (t0 >= 1.00000000e-10));
    let t12: f32 = select(t11, 1.0, b1);
    let t13: f32 = ((1.0 - (m.q0.x * t9)) / t12);
    let t14: f32 = select(t13, (0.333333333 + ((0.133333333 + ((0.0761904762 + ((0.0507936508 + ((0.0369408369 + (0.0284160284 * t0)) * t0)) * t0)) * t0)) * t0)), b1);
    let t15: f32 = (m.q1.w * t14);
    return Bivector(
        vec3<f32>((m.q0.y * t10), (m.q0.z * t10), (m.q0.w * t10)),
        vec3<f32>(((m.q0.y * t15) + (m.q1.x * t10)), ((m.q0.z * t15) + (m.q1.y * t10)), ((m.q0.w * t15) + (m.q1.z * t10)))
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

// Layer-3 TransAlg: GGX Trowbridge-Reitz NDF
fn ggx_ndf(alpha: f32, ndh: f32) -> f32 {
    let t0: f32 = (alpha * alpha);
    let t1: f32 = select(ndh, 0.0, (0.0 >= ndh));
    let t2: f32 = (1.0 + ((t0 - 1.0) * (t1 * t1)));
    let t3: f32 = (t0 / (3.141592654 * (t2 * t2)));
    let t4: f32 = select(0.0, t3, (ndh > 0.0));
    return t4;
}

// Layer-3 TransAlg: Cook-Torrance GGX-Smith-Schlick specular BRDF
fn brdf_ggx_cook_torrance(alpha: f32, f0: f32, n: vec3<f32>, wi: vec3<f32>, wo: vec3<f32>) -> f32 {
    let t0: f32 = (((n.x * wi.x) + (n.y * wi.y)) + (n.z * wi.z));
    let t1: f32 = (((n.x * wo.x) + (n.y * wo.y)) + (n.z * wo.z));
    let b2: bool = ((t0 > 0.0) && (t1 > 0.0));
    let t3: f32 = (wi.x + wo.x);
    let t4: f32 = (wi.y + wo.y);
    let t5: f32 = (wi.z + wo.z);
    let t6: f32 = (((t3 * t3) + (t4 * t4)) + (t5 * t5));
    let t7: f32 = sqrt(t6);
    let t8: f32 = (1.0 / t7);
    let t9: f32 = select(0.0, t8, (t6 > 1.00000000e-12));
    let t10: f32 = (t3 * t9);
    let t11: f32 = (t4 * t9);
    let t12: f32 = (t5 * t9);
    let t13: f32 = (((wo.x * t10) + (wo.y * t11)) + (wo.z * t12));
    let t14: f32 = select(t13, 0.0, (0.0 >= t13));
    let t15: f32 = select(t14, 1.0, (1.0 <= t14));
    let t16: f32 = (1.0 - t15);
    let t17: f32 = (t16 * t16);
    let t18: f32 = (((n.x * t10) + (n.y * t11)) + (n.z * t12));
    let t19: f32 = (alpha * alpha);
    let t20: f32 = select(t18, 0.0, (0.0 >= t18));
    let t21: f32 = (1.0 + ((t19 - 1.0) * (t20 * t20)));
    let t22: f32 = (t19 / (3.141592654 * (t21 * t21)));
    let t23: f32 = select(0.0, t22, (t18 > 0.0));
    let t24: f32 = select(t0, 0.0, (0.0 >= t0));
    let t25: f32 = (t24 * t24);
    let t26: f32 = sqrt((((1.0 - t25) * t19) + t25));
    let t27: f32 = select(t1, 0.0, (0.0 >= t1));
    let t28: f32 = (t27 * t27);
    let t29: f32 = sqrt((((1.0 - t28) * t19) + t28));
    let t30: f32 = ((t26 * t27) + (t29 * t24));
    let t31: f32 = select(1.00000000e-7, t30, (t30 >= 1.00000000e-7));
    let t32: f32 = (0.5 / t31);
    let t33: f32 = select(0.0, t32, b2);
    let t34: f32 = select(0.0, ((f0 + ((1.0 - f0) * (t16 * (t17 * t17)))) * (t23 * t33)), b2);
    return t34;
}

// Layer-3 TransAlg: Reinhard + Gamma display map (@RND.ToneGammaLaw)
fn tone_gamma_scalar(gamma: f32, x: f32) -> f32 {
    let t0: f32 = select(x, 0.0, (0.0 >= x));
    let t1: f32 = (t0 / (1.0 + t0));
    let t2: f32 = select(t1, 0.0, (0.0 >= t1));
    let t3: f32 = (1.0 / gamma);
    let t4: f32 = select(1.00000000e-20, t2, (t2 >= 1.00000000e-20));
    let t5: f32 = log(t4);
    let t6: f32 = exp((t3 * t5));
    let t7: f32 = select(0.0, t6, (t2 > 0.0));
    return t7;
}



// ==========================================================================
// Shared Pure-PGA / BMF Helper Functions (ZERO mat4x4, ZERO atomic)
// ==========================================================================
fn id_motor() -> Motor { return Motor(vec4<f32>(1.0, 0.0, 0.0, 0.0), vec4<f32>(0.0)); }
fn zero_biv() -> Bivector { return Bivector(vec3<f32>(0.0), vec3<f32>(0.0)); }
fn biv_add(a: Bivector, b: Bivector) -> Bivector { return Bivector(a.e + b.e, a.i + b.i); }
fn biv_scale(s: f32, b: Bivector) -> Bivector { return Bivector(s * b.e, s * b.i); }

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

fn pack_rect(tx0: u32, ty0: u32, tx1: u32, ty1: u32) -> u32 {
    return (tx0 & 0xFFu) | ((ty0 & 0xFFu) << 8u) | ((tx1 & 0xFFu) << 16u) | ((ty1 & 0xFFu) << 24u);
}

fn cayley_4step_y(yaw: f32) -> Motor {
    let q = cayley_step(Bivector(vec3<f32>(0.0, 0.25 * yaw, 0.0), vec3<f32>(0.0)));
    let q2 = motor_mul(q, q);
    return motor_mul(q2, q2);
}

fn cayley_4step_x(pitch: f32) -> Motor {
    let q = cayley_step(Bivector(vec3<f32>(0.25 * pitch, 0.0, 0.0), vec3<f32>(0.0)));
    let q2 = motor_mul(q, q);
    return motor_mul(q2, q2);
}

fn make_camera_motor(yaw: f32, pitch: f32, dist: f32, lookAt: vec3<f32>) -> Motor {
    let mFlipX = Motor(vec4<f32>(0.0, 1.0, 0.0, 0.0), vec4<f32>(0.0));
    let mOrbit = motor_mul(cayley_4step_y(yaw), cayley_4step_x(pitch));
    let off    = unit_motor_apply_dir(mOrbit, vec3<f32>(0.0, 0.0, dist));
    let camPos = lookAt + off;
    return motor_mul(make_translator(camPos), motor_mul(mOrbit, mFlipX));
}

fn sclerp_motor(m0: Motor, m1: Motor, u: f32) -> Motor {
    let mRel = motor_align(motor_mul(motor_rev(m0), m1));
    let gen  = motor_log(mRel);
    return spin_normalize(motor_mul(m0, motor_exp(biv_scale(u, gen))));
}

fn safe_norm3(v: vec3<f32>, fallback: vec3<f32>) -> vec3<f32> {
    let l2 = dot(v, v);
    if (l2 > 1e-10) { return v / sqrt(l2); }
    return fallback;
}

fn ik_frame_motor(pos: vec3<f32>, dirX: vec3<f32>, planeN: vec3<f32>) -> Motor {
    let uz = safe_norm3(planeN, vec3<f32>(0.0, 0.0, 1.0));
    let ux = safe_norm3(dirX,   vec3<f32>(1.0, 0.0, 0.0));
    let uy = safe_norm3(cross(uz, ux), vec3<f32>(0.0, 1.0, 0.0));
    return basis_to_motor(pos, ux, uy, uz);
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
    for (var i: u32 = 0u; i < srcCnt; i += 1u) {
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

fn tower_block_albedo(bi: u32) -> vec3<f32> {
    let k = bi % 6u;
    if (k == 0u) { return vec3<f32>(0.05, 0.34, 0.46); }
    if (k == 1u) { return vec3<f32>(0.04, 0.44, 0.32); }
    if (k == 2u) { return vec3<f32>(0.76, 0.36, 0.06); }
    if (k == 3u) { return vec3<f32>(0.09, 0.28, 0.72); }
    if (k == 4u) { return vec3<f32>(0.76, 0.16, 0.08); }
    return vec3<f32>(0.42, 0.16, 0.62);
}

// ==========================================================================
// STAGE A1: Closed-Form 32-Basis CGA-IK + ScLERP Camera + Kinematic Twist
//           (@ENG.UnifiedABIDef(3), @ENG.IKKinematicLink, 0 B ShMem)
// Disjoint R/W: reads FrameParams, BodySoA_A; writes BodySoA_B, SphSlots
// ==========================================================================
@group(0) @binding(0) var<uniform> a1Params: FrameParams;
@group(0) @binding(1) var<storage, read> a1In: BodySoA;
@group(0) @binding(2) var<storage, read_write> a1Out: BodySoA;
@group(0) @binding(3) var<storage, read_write> a1Sph: array<SphSlot>;

fn a1_set_body(idx: u32, m: Motor, h: vec3<f32>, mass: f32, role: u32, alb: vec3<f32>, rough: f32, f0: f32) {
    a1Out.m[idx]        = m;
    a1Out.mPrev[idx]    = m;
    a1Out.bE[idx]       = vec4<f32>(0.0, 0.0, 0.0, f32(role));
    a1Out.bI[idx]       = vec4<f32>(0.0);
    a1Out.bPreE[idx]    = vec4<f32>(0.0);
    a1Out.bPreI[idx]    = vec4<f32>(0.0);
    a1Out.halfExt[idx]  = vec4<f32>(h, mass);
    if (role == 1u) {
        let j1 = (mass / 3.0) * (h.y * h.y + h.z * h.z);
        let j2 = (mass / 3.0) * (h.z * h.z + h.x * h.x);
        let j3 = (mass / 3.0) * (h.x * h.x + h.y * h.y);
        a1Out.iner[idx]    = vec4<f32>(mass, j1, j2, j3);
        a1Out.invIner[idx] = vec4<f32>(1.0 / mass, 1.0 / j1, 1.0 / j2, 1.0 / j3);
    } else {
        a1Out.iner[idx]    = vec4<f32>(0.0);
        a1Out.invIner[idx] = vec4<f32>(0.0);
    }
    a1Out.albedoRg[idx] = vec4<f32>(alb, rough);
    a1Out.matExtra[idx] = vec4<f32>(f0, f32(role), 0.0, 0.0);
}

fn a1_write_sph_slot(si: u32, cWorld: vec3<f32>, r: f32, alb: vec3<f32>, rough: f32, f0: f32, camRev: Motor) {
    a1Out.ikJoints[si] = vec4<f32>(cWorld, r);
    let cCam   = unit_motor_apply_point(camRev, cWorld);
    let zNear  = a1Params.f0.z;
    let focal  = a1Params.f0.w;
    let wU     = a1Params.u0.x;
    let hU     = a1Params.u0.y;
    let tilesX = a1Params.u0.z;
    let tilesY = a1Params.u0.w;
    if (cCam.z + r < zNear) {
        a1Sph[si] = SphSlot(vec4<f32>(cCam, r), vec4<f32>(alb, rough), vec4<f32>(f0, bitcast<f32>(si), 0.0, bitcast<f32>(0u)));
        return;
    }
    var tx0: u32 = 0u; var ty0: u32 = 0u;
    var tx1: u32 = tilesX - 1u; var ty1: u32 = tilesY - 1u;
    if (cCam.z > r + 1e-4) {
        let uv   = cga_sphere_tangent_aabb(focal, cCam, r);
        let wF   = f32(wU); let hF = f32(hU); let invS = 0.5 * hF;
        let pxMin = i32(floor(uv.x * invS + 0.5 * wF));
        let pyMin = i32(floor(uv.y * invS + 0.5 * hF));
        let pxMax = i32(floor(uv.z * invS + 0.5 * wF));
        let pyMax = i32(floor(uv.w * invS + 0.5 * hF));
        let wI = i32(wU); let hI = i32(hU);
        if (pxMax < 0 || pyMax < 0 || pxMin >= wI || pyMin >= hI) {
            a1Sph[si] = SphSlot(vec4<f32>(cCam, r), vec4<f32>(alb, rough), vec4<f32>(f0, bitcast<f32>(si), 0.0, bitcast<f32>(0u)));
            return;
        }
        let tXM = i32(tilesX) - 1; let tYM = i32(tilesY) - 1;
        tx0 = u32(clamp(pxMin >> 4, 0, tXM));
        ty0 = u32(clamp(pyMin >> 4, 0, tYM));
        tx1 = u32(clamp(min(wI - 1, pxMax) >> 4, 0, tXM));
        ty1 = u32(clamp(min(hI - 1, pyMax) >> 4, 0, tYM));
    }
    let rect = pack_rect(tx0, ty0, tx1, ty1);
    a1Sph[si] = SphSlot(
        vec4<f32>(cCam, r),
        vec4<f32>(alb, rough),
        vec4<f32>(f0, bitcast<f32>(si), bitcast<f32>(rect), bitcast<f32>(1u))
    );
}

@compute @workgroup_size(1, 1, 1)
fn stage_a1_ik_kinematic() {
    let flags      = a1Params.u1.w;
    let resetReq   = ((flags & 8u) != 0u) || (a1In.metaU.w == 0u);
    let isPaused   = (flags & 16u) != 0u;
    let doStep     = (flags & 32u) != 0u;
    let ikAuto     = (flags & 64u) != 0u;
    let camSwitch  = (flags & 128u) != 0u;
    let nTiers     = clamp(a1Params.u2.x, 5u, 8u);
    let tipIdx     = nTiers;
    let link1Idx   = nTiers + 1u;
    let link2Idx   = nTiers + 2u;
    let numPhys    = nTiers + 1u;
    let numVis     = nTiers + 3u;
    let floorId    = numVis;
    let frameDt    = clamp(a1Params.f0.x, 0.004, 0.033);
    let focal      = a1Params.f0.w;

    // 1. Copy BodySoA_A -> BodySoA_B or initialize anisotropic 5..8-tier tower
    var sweepPhase: f32 = 0.0;
    var simTime:    f32 = 0.0;
    var jacDiv:     f32 = 0.0;
    var idealTop:   f32 = (2.0 * f32(nTiers) - 1.0) * 0.45;

    if (resetReq) {
        let hTow = vec3<f32>(0.18, 0.45, 0.18); // exact 1 : 2.5 : 1 anisotropic block
        for (var i: u32 = 0u; i < MAX_BODIES; i += 1u) {
            a1_set_body(i, id_motor(), vec3<f32>(0.01), 0.0, 0u, vec3<f32>(0.5), 0.5, 0.04);
        }
        for (var i: u32 = 0u; i < nTiers; i += 1u) {
            let yC = hTow.y + f32(i) * (2.0 * hTow.y);
            a1_set_body(i, make_translator(vec3<f32>(0.0, yC, 0.0)), hTow, 1.0, 1u, tower_block_albedo(i), 0.36, 0.06);
        }
        a1Out.metaU = vec4<u32>(numPhys, nTiers, floorId, 1u);
    } else {
        a1Out.metaU = a1In.metaU;
        sweepPhase  = a1In.ikState0.x;
        simTime     = a1In.ikState0.y;
        idealTop    = a1In.ikState0.w;
        jacDiv      = a1In.ikState1.z;
        for (var i: u32 = 0u; i < MAX_BODIES; i += 1u) {
            a1Out.m[i]        = a1In.m[i];
            a1Out.mPrev[i]    = a1In.mPrev[i];
            a1Out.bE[i]       = a1In.bE[i];
            a1Out.bI[i]       = a1In.bI[i];
            a1Out.bPreE[i]    = a1In.bPreE[i];
            a1Out.bPreI[i]    = a1In.bPreI[i];
            a1Out.halfExt[i]  = a1In.halfExt[i];
            a1Out.iner[i]     = a1In.iner[i];
            a1Out.invIner[i]  = a1In.invIner[i];
            a1Out.albedoRg[i] = a1In.albedoRg[i];
            a1Out.matExtra[i] = a1In.matExtra[i];
        }
    }

    // 2. Pure PGA Camera (switchM + ScLERP preset blend OR manual Cayley orbit)
    var camM: Motor;
    if (camSwitch) {
        let mFrom = make_camera_motor(a1Params.f5.x, a1Params.f5.y, a1Params.f5.z, vec3<f32>(a1Params.f9.y, a1Params.f5.w, a1Params.f9.x));
        let mTo   = make_camera_motor(a1Params.f6.x, a1Params.f6.y, a1Params.f6.z, vec3<f32>(a1Params.f9.z, a1Params.f6.w, a1Params.f9.x));
        let uB    = clamp(a1Params.f4.w, 0.0, 1.0);
        let smoothU = uB * uB * (3.0 - 2.0 * uB);
        camM = sclerp_motor(mFrom, mTo, smoothU);
    } else {
        let lookAt = vec3<f32>(a1Params.f8.z, a1Params.f8.w, a1Params.f9.x);
        camM = make_camera_motor(a1Params.f4.x, a1Params.f4.y, a1Params.f4.z, lookAt);
    }
    let camR = motor_rev(camM);
    let camP = unit_motor_apply_point(camM, vec3<f32>(0.0));
    a1Out.camMotor    = camM;
    a1Out.camRev      = camR;
    a1Out.camPosFocal = vec4<f32>(camP, focal);

    // Studio overhead key light calibrated for Reinhard + Gamma (@RND.ToneGammaLaw)
    let lAng = a1Params.f2.z;
    a1Out.lightPos = vec4<f32>(5.4 * cos(lAng), 7.2, 5.4 * sin(lAng), 1.0);
    a1Out.lightCol = vec4<f32>(26.0, 24.8, 22.8, 1.0);

    // 3. Closed-Form 32-Basis CGA 2-Link IK (@NSA.CGA2LinkIK, ZERO trig!)
    let shoulder = a1Params.f7.xyz;
    let l1       = a1Params.f7.w;
    let l2       = a1Params.f8.x;
    let tipHalf  = a1Params.f8.y;
    let planeN   = vec3<f32>(0.0, 0.0, 1.0);
    var rawTarg  = a1Params.f3.xyz;
    if (ikAuto) {
        if (!resetReq && !isPaused && doStep && jacDiv < 0.5) {
            sweepPhase = sweepPhase + frameDt * clamp(a1Params.f3.w, 0.1, 3.0);
        }
        // Smooth arc starting clear left of the tower, then sweeping into mid-tower blocks
        let sx = -0.34 + 0.78 * sin(sweepPhase - 1.15);
        let sy = 2.45 + 0.58 * sin(2.0 * sweepPhase);
        rawTarg = vec3<f32>(sx, sy, 0.0);
    }
    let ikRes  = cga_ik_solve_3d(rawTarg - shoulder, l1, l2, planeN, vec3<f32>(1.0, 0.0, 0.0));
    let effTip = shoulder + ikRes.effTargetFlags.xyz;
    let elbow  = shoulder + select(ikRes.elbowPlusHSq.xyz, ikRes.elbowMinus.xyz, a1Params.u3.w == 1u);
    let rawPSq = ikRes.rawMidPSq.w;
    let isClmp = ikRes.effTargetFlags.w;

    // Kinematic end-effector Motor M_ik^next & logarithmic frame Twist B_ik (@ENG.UnifiedABIDef(3))
    let mTipNext = ik_frame_motor(effTip, effTip - elbow, planeN);
    let hTip     = vec3<f32>(tipHalf, tipHalf, tipHalf);
    if (resetReq) {
        a1_set_body(tipIdx, mTipNext, hTip, 0.0, 2u, vec3<f32>(0.07, 0.22, 0.80), 0.22, 0.28);
    } else if (!isPaused && doStep && jacDiv < 0.5) {
        let mTipPrev = spin_normalize(a1In.m[tipIdx]);
        let bTipRaw  = vel_recovery(frameDt, mTipPrev, mTipNext);
        // Safely clamp extreme single-frame jumps (e.g., elbow branch flip or rapid manual drag)
        let wLen     = sqrt(max(0.0, dot(bTipRaw.e, bTipRaw.e)));
        let vLen     = sqrt(max(0.0, dot(bTipRaw.i, bTipRaw.i)));
        let maxW     = 14.0;
        let maxV     = 6.5;
        let bTipE    = select(bTipRaw.e, bTipRaw.e * (maxW / wLen), wLen > maxW);
        let bTipI    = select(bTipRaw.i, bTipRaw.i * (maxV / vLen), vLen > maxV);
        a1Out.m[tipIdx]  = mTipPrev;
        a1Out.bE[tipIdx] = vec4<f32>(bTipE, 2.0);
        a1Out.bI[tipIdx] = vec4<f32>(bTipI, 0.0);
    } else {
        // While paused, follow manual IK drag cleanly with zero velocity
        a1Out.m[tipIdx]  = mTipNext;
        a1Out.bE[tipIdx] = vec4<f32>(0.0, 0.0, 0.0, 2.0);
        a1Out.bI[tipIdx] = vec4<f32>(0.0);
    }

    // 2 visual OBB arm links (role = 3: rendered & shadow-cast, excluded from physics)
    let d1V   = elbow - shoulder;
    let d2V   = effTip - elbow;
    let hl1   = max(0.05, 0.5 * sqrt(max(0.0, dot(d1V, d1V))));
    let hl2   = max(0.05, 0.5 * sqrt(max(0.0, dot(d2V, d2V))));
    let mL1   = ik_frame_motor(0.5 * (shoulder + elbow), d1V, planeN);
    let mL2   = ik_frame_motor(0.5 * (elbow + effTip),   d2V, planeN);
    a1_set_body(link1Idx, mL1, vec3<f32>(hl1, 0.072, 0.072), 0.0, 3u, vec3<f32>(0.16, 0.22, 0.30), 0.28, 0.42);
    a1_set_body(link2Idx, mL2, vec3<f32>(hl2, 0.062, 0.062), 0.0, 3u, vec3<f32>(0.24, 0.29, 0.36), 0.26, 0.45);

    a1Out.ikState0 = vec4<f32>(sweepPhase, simTime, f32(nTiers - 1u), idealTop);
    a1Out.ikState1 = vec4<f32>(rawPSq, isClmp, jacDiv, f32(numVis));

    // 4. Write 4 Local CGA Analytic Joint Spheres into SphSlots (@RST.CGAPrimitive)
    a1_write_sph_slot(0u, shoulder, 0.16, vec3<f32>(0.04, 0.45, 0.36), 0.20, 0.48, camR);
    a1_write_sph_slot(1u, elbow,    0.14, vec3<f32>(0.86, 0.42, 0.04), 0.18, 0.55, camR);
    a1_write_sph_slot(2u, effTip,   0.13, vec3<f32>(0.82, 0.10, 0.07), 0.18, 0.55, camR);
    let beaconCol = select(vec3<f32>(0.06, 0.34, 0.82), vec3<f32>(0.88, 0.07, 0.06), isClmp > 0.5);
    a1_write_sph_slot(3u, rawTarg,  0.085, beaconCol, 0.22, 0.40, camR);
}

// ==========================================================================
// STAGE B1: Velocity+Spin-Expanded Speculative Broadphase + Blelloch Compact
//           (@GPH.SpecBroadphase, 1,024 B ShMem, strict R cap W == empty)
// ==========================================================================
@group(0) @binding(0) var<uniform> b1Params: FrameParams;
@group(0) @binding(1) var<storage, read> b1Bodies: BodySoA;
@group(0) @binding(2) var<storage, read_write> b1Broad: BroadBuf;

var<workgroup> wgB1Scan: array<u32, 256>; // 1,024 B (<= 120 pairs for N <= 16)

@compute @workgroup_size(256, 1, 1)
fn stage_b1_broadphase(@builtin(local_invocation_index) lid: u32) {
    let nB      = min(b1Bodies.metaU.x, MAX_BODIES);
    let gravG   = clamp(b1Params.f2.x, 0.5, 15.0);
    let frameDt = clamp(b1Params.f0.x, 0.004, 0.033);

    if (lid < nB) {
        let m    = b1Bodies.m[lid];
        let h    = b1Bodies.halfExt[lid].xyz;
        let role = u32(b1Bodies.bE[lid].w + 0.5);
        let vB   = b1Bodies.bI[lid].xyz;
        let wB   = b1Bodies.bE[lid].xyz;
        let vMag = sqrt(max(0.0, dot(vB, vB)));
        let wMag = sqrt(max(0.0, dot(wB, wB)));
        let hMag = sqrt(max(0.0, dot(h, h)));
        let gTerm = select(0.0, 0.5 * gravG * frameDt * frameDt, role == 1u);
        let effM  = SPEC_MARGIN + (vMag + wMag * hMag) * frameDt + gTerm;
        let cen   = unit_motor_apply_point(m, vec3<f32>(0.0));
        let halfA = obb_world_aabb_half(m, h) + vec3<f32>(effM);
        b1Broad.aabbMin[lid] = vec4<f32>(cen - halfA, effM);
        b1Broad.aabbMax[lid] = vec4<f32>(cen + halfA, f32(role));
    }
    storageBarrier();

    let totalPairs = select(0u, (nB * (nB - 1u)) >> 1u, nB >= 2u);
    var flag: u32 = 0u;
    var pKey: u32 = 0u;
    if (lid < totalPairs) {
        var i: u32 = 0u;
        var rem: u32 = lid;
        loop {
            let rowLen = (nB - 1u) - i;
            if (rem < rowLen) { break; }
            rem -= rowLen;
            i += 1u;
        }
        let j     = i + 1u + rem;
        let roleI = u32(b1Broad.aabbMax[i].w + 0.5);
        let roleJ = u32(b1Broad.aabbMax[j].w + 0.5);
        if ((roleI == 1u || roleJ == 1u) && roleI != 0u && roleJ != 0u && roleI != 3u && roleJ != 3u) {
            let minI = b1Broad.aabbMin[i].xyz; let maxI = b1Broad.aabbMax[i].xyz;
            let minJ = b1Broad.aabbMin[j].xyz; let maxJ = b1Broad.aabbMax[j].xyz;
            if (minI.x <= maxJ.x && minJ.x <= maxI.x
                && minI.y <= maxJ.y && minJ.y <= maxI.y
                && minI.z <= maxJ.z && minJ.z <= maxI.z) {
                flag = 1u;
                pKey = pack_pair_key(i, j);
            }
        }
    }
    b1Broad.pairFlags[lid]   = flag;
    b1Broad.pairKeysRaw[lid] = pKey;
    wgB1Scan[lid]            = flag;

    var offset: u32 = 1u;
    for (var d: u32 = 128u; d > 0u; d = d >> 1u) {
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u;
            let bi = offset * (2u * lid + 2u) - 1u;
            wgB1Scan[bi] = wgB1Scan[bi] + wgB1Scan[ai];
        }
        offset = offset << 1u;
    }
    workgroupBarrier();
    if (lid == 0u) {
        b1Broad.header = vec4<u32>(wgB1Scan[255u], totalPairs, 0u, 0u);
        wgB1Scan[255u] = 0u;
    }
    for (var d: u32 = 1u; d < 256u; d = d << 1u) {
        offset = offset >> 1u;
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u;
            let bi = offset * (2u * lid + 2u) - 1u;
            let tmp = wgB1Scan[ai];
            wgB1Scan[ai] = wgB1Scan[bi];
            wgB1Scan[bi] = wgB1Scan[bi] + tmp;
        }
    }
    workgroupBarrier();
    if (flag == 1u) {
        b1Broad.candPairs[wgB1Scan[lid]] = pKey;
    }
}

// ==========================================================================
// STAGE B2a & B2b: Parallel OBB SAT + 4-Side @PGA.Clip Narrowphase + Compact
// ==========================================================================
@group(0) @binding(0) var<storage, read> b2aBodies: BodySoA;
@group(0) @binding(1) var<storage, read> b2aBroad: BroadBuf;
@group(0) @binding(2) var<storage, read_write> b2aCand: CandMfBuf;

fn build_reduced_manifold(
    bodyA: u32, bodyB: u32,
    piB: vec4<f32>, nW: vec3<f32>, mARev: Motor,
    candsPtr: ptr<function, array<vec4<f32>, 12>>, candCnt: u32
) -> ManifoldItem {
    var chosen: array<u32, 4> = array<u32, 4>(0u, 1u, 2u, 3u);
    var outCnt: u32 = candCnt;
    if (candCnt > 4u) {
        var i0: u32 = 0u; var minG: f32 = (*candsPtr)[0u].w;
        for (var i: u32 = 1u; i < candCnt; i += 1u) {
            if ((*candsPtr)[i].w < minG) { minG = (*candsPtr)[i].w; i0 = i; }
        }
        let q0 = (*candsPtr)[i0].xyz;
        var i1: u32 = 0u; var maxD2: f32 = -1.0;
        for (var i: u32 = 0u; i < candCnt; i += 1u) {
            if (i == i0) { continue; }
            let d = (*candsPtr)[i].xyz - q0; let d2 = dot(d, d);
            if (d2 > maxD2) { maxD2 = d2; i1 = i; }
        }
        let q1 = (*candsPtr)[i1].xyz;
        var i2: u32 = 0u; var maxA2: f32 = -1.0;
        for (var i: u32 = 0u; i < candCnt; i += 1u) {
            if (i == i0 || i == i1) { continue; }
            let area = abs(dot(cross(q1 - q0, (*candsPtr)[i].xyz - q0), nW));
            if (area > maxA2) { maxA2 = area; i2 = i; }
        }
        let q2 = (*candsPtr)[i2].xyz;
        let a012 = dot(cross(q1 - q0, q2 - q0), nW);
        let qa = q0; let qb = select(q2, q1, a012 >= 0.0); let qc = select(q1, q2, a012 >= 0.0);
        let baseA = abs(a012);
        var i3: u32 = 0u; var maxH4: f32 = -1.0;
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
    item.normW = vec4<f32>(nW, penInit);
    return item;
}

fn b2a_normalize_dyn_a(rawMf: ManifoldItem) -> ManifoldItem {
    let iA   = rawMf.infoU.x;
    let iB   = rawMf.infoU.y;
    let nB   = b2aBodies.metaU.x;
    let dynA = (iA < nB) && (u32(b2aBodies.bE[iA].w + 0.5) == 1u);
    let dynB = (iB < nB) && (u32(b2aBodies.bE[iB].w + 0.5) == 1u);
    if (dynA || !dynB) { return rawMf; }
    let mOldA = b2aBodies.m[iA]; let mOldB = b2aBodies.m[iB];
    let nPts  = rawMf.infoU.z;
    let nWOld = rawMf.normW.xyz; let nWNew = -nWOld;
    var pAvg  = vec3<f32>(0.0);
    for (var k: u32 = 0u; k < nPts; k += 1u) {
        pAvg += unit_motor_apply_point(mOldA, rawMf.pts[k].rA.xyz);
    }
    pAvg = pAvg / max(f32(nPts), 1.0);
    let mNewBRev = motor_rev(mOldA); let mNewARev = motor_rev(mOldB);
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
    outMf.normW = vec4<f32>(nWNew, penInit);
    return outMf;
}

fn b2a_eval_obb_obb(biA: u32, biB: u32, margin: f32) -> ManifoldItem {
    var emptyMf: ManifoldItem;
    emptyMf.infoU = vec4<u32>(0u, 0u, 0u, 0u);
    let mA = b2aBodies.m[biA]; let mB = b2aBodies.m[biB];
    let hA = b2aBodies.halfExt[biA].xyz; let hB = b2aBodies.halfExt[biB].xyz;
    let cA = unit_motor_apply_point(mA, vec3<f32>(0.0));
    let cB = unit_motor_apply_point(mB, vec3<f32>(0.0));
    let u0 = unit_motor_apply_dir(mA, vec3<f32>(1.0, 0.0, 0.0));
    let u1 = unit_motor_apply_dir(mA, vec3<f32>(0.0, 1.0, 0.0));
    let u2 = unit_motor_apply_dir(mA, vec3<f32>(0.0, 0.0, 1.0));
    let v0 = unit_motor_apply_dir(mB, vec3<f32>(1.0, 0.0, 0.0));
    let v1 = unit_motor_apply_dir(mB, vec3<f32>(0.0, 1.0, 0.0));
    let v2 = unit_motor_apply_dir(mB, vec3<f32>(0.0, 0.0, 1.0));
    let dc = cA - cB;
    var bestScore: f32 = -1e9; var bestKind: i32 = 0;
    var bestIdx0: i32 = 0; var bestIdx1: i32 = 0;
    var bestNW: vec3<f32> = vec3<f32>(0.0, 1.0, 0.0);
    for (var j: i32 = 0; j < 3; j += 1) {
        let ax  = obb_axis_get(v0, v1, v2, j);
        let d   = dot(dc, ax);
        let sep = abs(d) - (obb_support_r(u0, u1, u2, hA, ax) + obb_support_r(v0, v1, v2, hB, ax));
        if (sep > margin) { return emptyMf; }
        if (sep > bestScore) { bestScore = sep; bestKind = 0; bestIdx0 = j; bestNW = select(-ax, ax, d >= 0.0); }
    }
    for (var i: i32 = 0; i < 3; i += 1) {
        let ax  = obb_axis_get(u0, u1, u2, i);
        let d   = dot(dc, ax);
        let sep = abs(d) - (obb_support_r(u0, u1, u2, hA, ax) + obb_support_r(v0, v1, v2, hB, ax));
        if (sep > margin) { return emptyMf; }
        if (sep > bestScore) { bestScore = sep; bestKind = 1; bestIdx0 = i; bestNW = select(-ax, ax, d >= 0.0); }
    }
    for (var i: i32 = 0; i < 3; i += 1) {
        let ui = obb_axis_get(u0, u1, u2, i);
        for (var j: i32 = 0; j < 3; j += 1) {
            let vj = obb_axis_get(v0, v1, v2, j);
            let cr = cross(ui, vj); let l2 = dot(cr, cr);
            if (l2 <= 1e-6) { continue; }
            let ax  = cr / sqrt(l2); let d = dot(dc, ax);
            let sep = abs(d) - (obb_support_r(u0, u1, u2, hA, ax) + obb_support_r(v0, v1, v2, hB, ax));
            if (sep > margin) { return emptyMf; }
            let sc = sep - 1e-4;
            if (sc > bestScore) { bestScore = sc; bestKind = 2; bestIdx0 = i; bestIdx1 = j; bestNW = select(-ax, ax, d >= 0.0); }
        }
    }
    if (bestKind == 2) {
        let eA = obb_axis_get(u0, u1, u2, bestIdx0); let eB = obb_axis_get(v0, v1, v2, bestIdx1);
        let hEA = vec3_comp(hA, bestIdx0); let hEB = vec3_comp(hB, bestIdx1);
        var midA = cA; var midB = cB;
        for (var k: i32 = 0; k < 3; k += 1) {
            if (k != bestIdx0) { let ax = obb_axis_get(u0, u1, u2, k); let hk = vec3_comp(hA, k); midA += ax * select(hk, -hk, dot(ax, bestNW) >= 0.0); }
            if (k != bestIdx1) { let ax = obb_axis_get(v0, v1, v2, k); let hk = vec3_comp(hB, k); midB += ax * select(-hk, hk, dot(ax, bestNW) >= 0.0); }
        }
        let a0 = midA - eA * hEA; let a1 = midA + eA * hEA;
        let b0 = midB - eB * hEB; let b1 = midB + eB * hEB;
        let d1 = a1 - a0; let d2 = b1 - b0; let r = a0 - b0;
        let aa = dot(d1, d1); let ee = dot(d2, d2); let ff = dot(d2, r);
        let cc = dot(d1, r); let bb = dot(d1, d2); let den = aa * ee - bb * bb;
        var s: f32 = 0.0;
        if (den > 1e-8) { s = clamp((bb * ff - cc * ee) / den, 0.0, 1.0); }
        var t: f32 = (bb * s + ff) / max(ee, 1e-8);
        if (t < 0.0) { t = 0.0; s = clamp(-cc / max(aa, 1e-8), 0.0, 1.0); }
        else if (t > 1.0) { t = 1.0; s = clamp((bb - cc) / max(aa, 1e-8), 0.0, 1.0); }
        let pA = a0 + d1 * s; let pB = b0 + d2 * t; let g = dot(pA - pB, bestNW);
        if (g > margin) { return emptyMf; }
        let mBRev = motor_rev(mB); let rB = unit_motor_apply_point(mBRev, pB);
        let nB = unit_motor_apply_dir(mBRev, bestNW); let piB = vec4<f32>(nB, -dot(nB, rB));
        var cands: array<vec4<f32>, 12>; cands[0u] = vec4<f32>(pA, g);
        return b2a_normalize_dyn_a(build_reduced_manifold(biA, biB, piB, bestNW, motor_rev(mA), &cands, 1u));
    }
    var incIdx: u32 = biA; var ownIdx: u32 = biB; var nW: vec3<f32> = bestNW;
    if (bestKind == 1) { incIdx = biB; ownIdx = biA; nW = -bestNW; }
    let mInc = b2aBodies.m[incIdx]; let hInc = b2aBodies.halfExt[incIdx].xyz;
    let mOwn = b2aBodies.m[ownIdx]; let hOwn = b2aBodies.halfExt[ownIdx].xyz;
    let cOwn = unit_motor_apply_point(mOwn, vec3<f32>(0.0));
    let o0 = unit_motor_apply_dir(mOwn, vec3<f32>(1.0, 0.0, 0.0));
    let o1 = unit_motor_apply_dir(mOwn, vec3<f32>(0.0, 1.0, 0.0));
    let o2 = unit_motor_apply_dir(mOwn, vec3<f32>(0.0, 0.0, 1.0));
    let cInc = unit_motor_apply_point(mInc, vec3<f32>(0.0));
    let i0 = unit_motor_apply_dir(mInc, vec3<f32>(1.0, 0.0, 0.0));
    let i1 = unit_motor_apply_dir(mInc, vec3<f32>(0.0, 1.0, 0.0));
    let i2 = unit_motor_apply_dir(mInc, vec3<f32>(0.0, 0.0, 1.0));
    let s1Idx = (bestIdx0 + 1) % 3; let s2Idx = (bestIdx0 + 2) % 3;
    let hOwnN = vec3_comp(hOwn, bestIdx0);
    let axS1 = obb_axis_get(o0, o1, o2, s1Idx); let axS2 = obb_axis_get(o0, o1, o2, s2Idx);
    let hS1 = vec3_comp(hOwn, s1Idx); let hS2 = vec3_comp(hOwn, s2Idx);
    var incFaceIdx: i32 = 0; var incFaceSgn: f32 = 1.0; var minDot: f32 = 1e9;
    for (var k: i32 = 0; k < 3; k += 1) {
        let ax = obb_axis_get(i0, i1, i2, k); let d = dot(ax, nW);
        if (d < minDot)  { minDot = d;  incFaceIdx = k; incFaceSgn = 1.0; }
        if (-d < minDot) { minDot = -d; incFaceIdx = k; incFaceSgn = -1.0; }
    }
    let incN  = obb_axis_get(i0, i1, i2, incFaceIdx);
    let incS1 = obb_axis_get(i0, i1, i2, (incFaceIdx + 1) % 3);
    let incS2 = obb_axis_get(i0, i1, i2, (incFaceIdx + 2) % 3);
    let fc  = cInc + incN * (incFaceSgn * vec3_comp(hInc, incFaceIdx));
    let dS1 = incS1 * vec3_comp(hInc, (incFaceIdx + 1) % 3);
    let dS2 = incS2 * vec3_comp(hInc, (incFaceIdx + 2) % 3);
    var polyA: array<vec3<f32>, 12>; var polyB: array<vec3<f32>, 12>;
    polyA[0u] = fc - dS1 - dS2; polyA[1u] = fc + dS1 - dS2;
    polyA[2u] = fc + dS1 + dS2; polyA[3u] = fc - dS1 + dS2;
    var cnt: u32 = 4u;
    cnt = clip_poly_plane(vec4<f32>(-axS1,  dot(axS1, cOwn) + hS1), &polyA, cnt, &polyB);
    cnt = clip_poly_plane(vec4<f32>( axS1, -dot(axS1, cOwn) + hS1), &polyB, cnt, &polyA);
    cnt = clip_poly_plane(vec4<f32>(-axS2,  dot(axS2, cOwn) + hS2), &polyA, cnt, &polyB);
    cnt = clip_poly_plane(vec4<f32>( axS2, -dot(axS2, cOwn) + hS2), &polyB, cnt, &polyA);
    if (cnt == 0u) { return emptyMf; }
    let mOwnRev = motor_rev(mOwn); let nB = unit_motor_apply_dir(mOwnRev, nW);
    let piB = vec4<f32>(nB, -hOwnN); let piBW = pushforward_plane(mOwn, piB);
    var cands: array<vec4<f32>, 12>; var candCnt: u32 = 0u;
    for (var k: u32 = 0u; k < cnt; k += 1u) {
        let q = polyA[k]; let g = plane_join_point(piBW, q);
        if (g <= margin && candCnt < 12u) { cands[candCnt] = vec4<f32>(q, g); candCnt += 1u; }
    }
    if (candCnt == 0u) { return emptyMf; }
    return b2a_normalize_dyn_a(build_reduced_manifold(incIdx, ownIdx, piB, nW, motor_rev(mInc), &cands, candCnt));
}

fn b2a_eval_obb_floor(bi: u32, floorId: u32, margin: f32) -> ManifoldItem {
    var emptyMf: ManifoldItem;
    emptyMf.infoU = vec4<u32>(0u, 0u, 0u, 0u);
    if (u32(b2aBodies.bE[bi].w + 0.5) != 1u) { return emptyMf; }
    let mA = b2aBodies.m[bi]; let h = b2aBodies.halfExt[bi].xyz;
    let pl = vec4<f32>(0.0, 1.0, 0.0, 0.0);
    var cands: array<vec4<f32>, 12>; var candCnt: u32 = 0u;
    for (var sx: i32 = -1; sx <= 1; sx += 2) {
        for (var sy: i32 = -1; sy <= 1; sy += 2) {
            for (var sz: i32 = -1; sz <= 1; sz += 2) {
                let pW = unit_motor_apply_point(mA, vec3<f32>(f32(sx) * h.x, f32(sy) * h.y, f32(sz) * h.z));
                let g  = plane_join_point(pl, pW);
                if (g <= margin && candCnt < 12u) { cands[candCnt] = vec4<f32>(pW, g); candCnt += 1u; }
            }
        }
    }
    if (candCnt == 0u) { return emptyMf; }
    return build_reduced_manifold(bi, floorId, pl, pl.xyz, motor_rev(mA), &cands, candCnt);
}

@compute @workgroup_size(256, 1, 1)
fn stage_b2a_narrow_eval(@builtin(local_invocation_index) lid: u32) {
    let qPairs  = min(b2aBroad.header.x, 224u);
    let nB      = min(b2aBodies.metaU.x, MAX_BODIES);
    let floorId = b2aBodies.metaU.z;
    let totalL  = min(qPairs + nB, MAX_CAND_MFS);
    if (lid == 0u) { b2aCand.header = vec4<u32>(totalL, 0u, 0u, 0u); }
    if (lid < totalL) {
        var item: ManifoldItem;
        if (lid < qPairs) {
            let pk = b2aBroad.candPairs[lid];
            let i = pk >> 16u; let j = pk & 0xFFFFu;
            let pMargin = b2aBroad.aabbMin[i].w + b2aBroad.aabbMin[j].w;
            item = b2a_eval_obb_obb(i, j, pMargin);
        } else {
            let bi = lid - qPairs;
            item = b2a_eval_obb_floor(bi, floorId, b2aBroad.aabbMin[bi].w);
        }
        b2aCand.mfFlags[lid] = item.infoU.w;
        b2aCand.candMfs[lid] = item;
    } else if (lid < MAX_CAND_MFS) {
        b2aCand.mfFlags[lid] = 0u;
    }
}

@group(0) @binding(0) var<storage, read> b2bCand: CandMfBuf;
@group(0) @binding(1) var<storage, read_write> b2bOut: ManifoldBuf;

var<workgroup> wgB2bScan: array<u32, 256>; // 1,024 B
var<workgroup> wgB2bPts:  array<u32, 256>; // 1,024 B (Total == 2,048 B)

@compute @workgroup_size(256, 1, 1)
fn stage_b2b_narrow_compact(@builtin(local_invocation_index) lid: u32) {
    let totalL = min(b2bCand.header.x, MAX_CAND_MFS);
    let flag   = select(0u, b2bCand.mfFlags[lid], lid < totalL);
    let nPts   = select(0u, b2bCand.candMfs[lid].infoU.z, flag == 1u);
    wgB2bScan[lid] = flag;
    wgB2bPts[lid]  = nPts;
    var offset: u32 = 1u;
    for (var d: u32 = 128u; d > 0u; d = d >> 1u) {
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u; let bi = offset * (2u * lid + 2u) - 1u;
            wgB2bScan[bi] = wgB2bScan[bi] + wgB2bScan[ai];
            wgB2bPts[bi]  = wgB2bPts[bi]  + wgB2bPts[ai];
        }
        offset = offset << 1u;
    }
    workgroupBarrier();
    if (lid == 0u) {
        b2bOut.header = vec4<u32>(min(wgB2bScan[255u], MAX_MANIFOLDS), wgB2bPts[255u], 0u, 0u);
        wgB2bScan[255u] = 0u;
    }
    for (var d: u32 = 1u; d < 256u; d = d << 1u) {
        offset = offset >> 1u;
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u; let bi = offset * (2u * lid + 2u) - 1u;
            let tmp = wgB2bScan[ai]; wgB2bScan[ai] = wgB2bScan[bi]; wgB2bScan[bi] = wgB2bScan[bi] + tmp;
        }
    }
    workgroupBarrier();
    if (flag == 1u) {
        let dst = wgB2bScan[lid];
        if (dst < MAX_MANIFOLDS) { b2bOut.manifolds[dst] = b2bCand.candMfs[lid]; }
    }
}

// ==========================================================================
// STAGE B3: Fixed 2-Slot Dynamic Incidence CSR (@GPH.IncidenceCSR, 1,156 B)
// ==========================================================================
@group(0) @binding(0) var<storage, read> b3Bodies: BodySoA;
@group(0) @binding(1) var<storage, read> b3Mfs: ManifoldBuf;
@group(0) @binding(2) var<storage, read_write> b3CSR: CSRBuf;

var<workgroup> wgB3Scan:   array<u32, 256>; // 1,024 B
var<workgroup> wgB3DigCnt: array<u32, 16>;  // 64 B
var<workgroup> wgB3DigOff: array<u32, 16>;  // 64 B
var<workgroup> wgB3NumE:   u32;             // 4 B

@compute @workgroup_size(256, 1, 1)
fn stage_b3_build_csr(@builtin(local_invocation_index) lid: u32) {
    let nB  = min(b3Bodies.metaU.x, MAX_BODIES);
    let nMf = min(b3Mfs.header.x, MAX_MANIFOLDS);
    var flag: u32 = 0u; var rawKey: u32 = 0u;
    let mIdx = lid >> 1u;
    if (mIdx < nMf) {
        let info = b3Mfs.manifolds[mIdx].infoU;
        let bId  = select(info.y, info.x, (lid & 1u) == 0u);
        let isDyn = (bId < nB) && (u32(b3Bodies.bE[bId].w + 0.5) == 1u);
        if (isDyn) { flag = 1u; rawKey = (bId << 16u) | (mIdx & 0xFFFFu); }
    }
    wgB3Scan[lid] = flag;
    var offset: u32 = 1u;
    for (var d: u32 = 128u; d > 0u; d = d >> 1u) {
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u; let bi = offset * (2u * lid + 2u) - 1u;
            wgB3Scan[bi] = wgB3Scan[bi] + wgB3Scan[ai];
        }
        offset = offset << 1u;
    }
    workgroupBarrier();
    if (lid == 0u) {
        wgB3NumE     = wgB3Scan[255u];
        b3CSR.header = vec4<u32>(wgB3Scan[255u], 0u, 0u, 0u);
        wgB3Scan[255u] = 0u;
    }
    for (var d: u32 = 1u; d < 256u; d = d << 1u) {
        offset = offset >> 1u;
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u; let bi = offset * (2u * lid + 2u) - 1u;
            let tmp = wgB3Scan[ai]; wgB3Scan[ai] = wgB3Scan[bi]; wgB3Scan[bi] = wgB3Scan[bi] + tmp;
        }
    }
    workgroupBarrier();
    if (flag == 1u) { b3CSR.keysA[wgB3Scan[lid]] = rawKey; }
    if (lid < 32u) { b3CSR.incStart[lid] = 0u; b3CSR.incEnd[lid] = 0u; }
    storageBarrier();
    let numE = workgroupUniformLoad(&wgB3NumE);

    // Even 4-pass radix sort: A->B->A->B->A lands sorted keys strictly in keysA
    for (var passIdx: u32 = 0u; passIdx < 4u; passIdx += 1u) {
        let shift = 16u + 4u * passIdx;
        let useA  = (passIdx & 1u) == 0u;
        let inR   = lid < numE;
        var myKey: u32 = 0u; var myDig: u32 = 99u;
        if (inR) { myKey = select(b3CSR.keysB[lid], b3CSR.keysA[lid], useA); myDig = (myKey >> shift) & 0xFu; }
        var myLocalRank: u32 = 0u;
        for (var dg: u32 = 0u; dg < 16u; dg += 1u) {
            wgB3Scan[lid] = select(0u, 1u, inR && myDig == dg);
            var offR: u32 = 1u;
            for (var s: u32 = 128u; s > 0u; s = s >> 1u) {
                workgroupBarrier();
                if (lid < s) {
                    let ai = offR * (2u * lid + 1u) - 1u; let bi = offR * (2u * lid + 2u) - 1u;
                    wgB3Scan[bi] = wgB3Scan[bi] + wgB3Scan[ai];
                }
                offR = offR << 1u;
            }
            workgroupBarrier();
            if (lid == 0u) { wgB3DigCnt[dg] = wgB3Scan[255u]; wgB3Scan[255u] = 0u; }
            for (var s: u32 = 1u; s < 256u; s = s << 1u) {
                offR = offR >> 1u;
                workgroupBarrier();
                if (lid < s) {
                    let ai = offR * (2u * lid + 1u) - 1u; let bi = offR * (2u * lid + 2u) - 1u;
                    let tmp = wgB3Scan[ai]; wgB3Scan[ai] = wgB3Scan[bi]; wgB3Scan[bi] = wgB3Scan[bi] + tmp;
                }
            }
            workgroupBarrier();
            if (inR && myDig == dg) { myLocalRank = wgB3Scan[lid]; }
            workgroupBarrier();
        }
        if (lid == 0u) {
            var run: u32 = 0u;
            for (var dg: u32 = 0u; dg < 16u; dg += 1u) { wgB3DigOff[dg] = run; run += wgB3DigCnt[dg]; }
        }
        workgroupBarrier();
        if (inR) {
            let dst = wgB3DigOff[myDig] + myLocalRank;
            if (useA) { b3CSR.keysB[dst] = myKey; } else { b3CSR.keysA[dst] = myKey; }
        }
        storageBarrier();
    }
    if (lid < numE) {
        let k = b3CSR.keysA[lid]; let bId = k >> 16u;
        b3CSR.csrManifolds[lid] = k & 0xFFFFu;
        if (lid == 0u || (b3CSR.keysA[lid - 1u] >> 16u) != bId) { b3CSR.incStart[bId] = lid; }
        if (lid + 1u == numE || (b3CSR.keysA[lid + 1u] >> 16u) != bId) { b3CSR.incEnd[bId] = lid + 1u; }
    }
}

// ==========================================================================
// STAGE B4: Zero-Atomic Bijective perm32 Bipartite MIS + mex Coloring
//           (@ADD.ColorNoRace, @GPU.PermMISColor, 1,024 B ShMem)
// ==========================================================================
@group(0) @binding(0) var<storage, read> b4Bodies: BodySoA;
@group(0) @binding(1) var<storage, read> b4Mfs: ManifoldBuf;
@group(0) @binding(2) var<storage, read> b4CSR: CSRBuf;
@group(0) @binding(3) var<storage, read_write> b4Col: ColorStateBuf;

var<workgroup> wgB4Flag: array<u32, 256>; // 1,024 B tree-reduction OR

@compute @workgroup_size(256, 1, 1)
fn stage_b4_mis_color(@builtin(local_invocation_index) lid: u32) {
    let nB  = min(b4Bodies.metaU.x, MAX_BODIES);
    let nMf = min(b4Mfs.header.x, MAX_MANIFOLDS);
    if (lid < MAX_MANIFOLDS) { b4Col.mfColor[lid] = UNCOLORED; }
    if (lid < 32u)           { b4Col.bestPerBody[lid] = UNCOLORED; }
    storageBarrier();

    var roundsRun: u32 = 0u;
    for (var round: u32 = 0u; round < MAX_MANIFOLDS; round += 1u) {
        var myUnc: u32 = 0u;
        for (var m: u32 = lid; m < nMf; m += WORKGROUP_SIZE) {
            if (b4Col.mfColor[m] == UNCOLORED) { myUnc = 1u; }
        }
        wgB4Flag[lid] = myUnc;
        for (var stride: u32 = 128u; stride > 0u; stride = stride >> 1u) {
            workgroupBarrier();
            if (lid < stride) { wgB4Flag[lid] = wgB4Flag[lid] | wgB4Flag[lid + stride]; }
        }
        let anyUnc = workgroupUniformLoad(&wgB4Flag[0]);
        if (anyUnc == 0u) { break; }
        roundsRun = round + 1u;

        for (var b: u32 = lid; b < nB; b += WORKGROUP_SIZE) {
            let isDyn = u32(b4Bodies.bE[b].w + 0.5) == 1u;
            var bestM: u32 = UNCOLORED; var bestP: u32 = 0u;
            if (isDyn) {
                for (var k: u32 = b4CSR.incStart[b]; k < b4CSR.incEnd[b]; k += 1u) {
                    let m = b4CSR.csrManifolds[k];
                    if (b4Col.mfColor[m] == UNCOLORED) {
                        let info = b4Mfs.manifolds[m].infoU;
                        let pr = perm32(pack_pair_key(info.x, info.y));
                        if (bestM == UNCOLORED || pr > bestP || (pr == bestP && m > bestM)) {
                            bestM = m; bestP = pr;
                        }
                    }
                }
            }
            b4Col.bestPerBody[b] = bestM;
        }
        storageBarrier();

        for (var m: u32 = lid; m < nMf; m += WORKGROUP_SIZE) {
            if (b4Col.mfColor[m] != UNCOLORED) { continue; }
            let info = b4Mfs.manifolds[m].infoU;
            let a = info.x; let b = info.y;
            let dynA = (a < nB) && (u32(b4Bodies.bE[a].w + 0.5) == 1u);
            let dynB = (b < nB) && (u32(b4Bodies.bE[b].w + 0.5) == 1u);
            let winA = (!dynA) || (b4Col.bestPerBody[a] == m);
            let winB = (!dynB) || (b4Col.bestPerBody[b] == m);
            if (winA && winB) {
                var maskLo: u32 = 0u; var maskHi: u32 = 0u;
                if (dynA) {
                    for (var k: u32 = b4CSR.incStart[a]; k < b4CSR.incEnd[a]; k += 1u) {
                        let nb = b4CSR.csrManifolds[k];
                        if (nb == m) { continue; }
                        let c = b4Col.mfColor[nb];
                        if (c < 32u) { maskLo |= (1u << c); }
                        else if (c < 64u) { maskHi |= (1u << (c - 32u)); }
                    }
                }
                if (dynB) {
                    for (var k: u32 = b4CSR.incStart[b]; k < b4CSR.incEnd[b]; k += 1u) {
                        let nb = b4CSR.csrManifolds[k];
                        if (nb == m) { continue; }
                        let c = b4Col.mfColor[nb];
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
                    for (var candC: u32 = 64u; candC < MAX_MANIFOLDS + 1u; candC += 1u) {
                        var taken = false;
                        if (dynA) {
                            for (var k: u32 = b4CSR.incStart[a]; k < b4CSR.incEnd[a]; k += 1u) {
                                let nb = b4CSR.csrManifolds[k];
                                if (nb != m && b4Col.mfColor[nb] == candC) { taken = true; break; }
                            }
                        }
                        if (!taken && dynB) {
                            for (var k: u32 = b4CSR.incStart[b]; k < b4CSR.incEnd[b]; k += 1u) {
                                let nb = b4CSR.csrManifolds[k];
                                if (nb != m && b4Col.mfColor[nb] == candC) { taken = true; break; }
                            }
                        }
                        if (!taken) { chosen = candC; break; }
                    }
                }
                b4Col.mfColor[m] = chosen;
            }
        }
        storageBarrier();
    }

    if (lid == 0u) {
        var numCols: u32 = 0u; var maxDeg: u32 = 0u; var maxPtC: u32 = 0u; var conflicts: u32 = 0u;
        for (var m: u32 = 0u; m < nMf; m += 1u) {
            let cm = b4Col.mfColor[m];
            if (cm != UNCOLORED) { numCols = max(numCols, cm + 1u); }
            let infoM = b4Mfs.manifolds[m].infoU;
            var deg: u32 = 0u;
            for (var m2: u32 = 0u; m2 < nMf; m2 += 1u) {
                if (m2 == m) { continue; }
                let info2 = b4Mfs.manifolds[m2].infoU;
                let a1 = infoM.x; let b1 = infoM.y; let a2 = info2.x; let b2 = info2.y;
                let dA1 = (a1 < nB) && (u32(b4Bodies.bE[a1].w + 0.5) == 1u);
                let dB1 = (b1 < nB) && (u32(b4Bodies.bE[b1].w + 0.5) == 1u);
                if ((dA1 && (a1 == a2 || a1 == b2)) || (dB1 && (b1 == a2 || b1 == b2))) {
                    deg += 1u;
                    if (m2 > m && b4Col.mfColor[m2] == cm) { conflicts += 1u; }
                }
            }
            maxDeg = max(maxDeg, deg);
        }
        for (var b: u32 = 0u; b < nB; b += 1u) {
            if (u32(b4Bodies.bE[b].w + 0.5) != 1u) { continue; }
            var ptsAtB: u32 = 0u;
            for (var k: u32 = b4CSR.incStart[b]; k < b4CSR.incEnd[b]; k += 1u) {
                ptsAtB += b4Mfs.manifolds[b4CSR.csrManifolds[k]].infoU.z;
            }
            maxPtC = max(maxPtC, ptsAtB);
        }
        let ptColEst = select(0u, maxPtC + select(0u, 1u, nMf > 1u), nMf > 0u);
        b4Col.header0 = vec4<u32>(numCols, nMf, roundsRun, maxDeg);
        b4Col.header1 = vec4<u32>(conflicts, ptColEst, 2u * ptColEst + 2u, 1u);
    }
}

// ==========================================================================
// STAGE B5: Zero-Truncation 4-Pass Radix Color Bucketing (A->B->A->B->A)
//           (@GPH.ColorBuckets, 1,152 B ShMem)
// ==========================================================================
@group(0) @binding(0) var<storage, read> b5Mfs: ManifoldBuf;
@group(0) @binding(1) var<storage, read> b5Col: ColorStateBuf;
@group(0) @binding(2) var<storage, read_write> b5Buck: ColorBucketsBuf;

var<workgroup> wgB5Scan:   array<u32, 256>; // 1,024 B
var<workgroup> wgB5DigCnt: array<u32, 16>;  // 64 B
var<workgroup> wgB5DigOff: array<u32, 16>;  // 64 B

@compute @workgroup_size(256, 1, 1)
fn stage_b5_color_bucket(@builtin(local_invocation_index) lid: u32) {
    let nMf = min(b5Mfs.header.x, MAX_MANIFOLDS);
    if (lid == 0u) {
        b5Buck.header0 = b5Col.header0;
        b5Buck.header1 = b5Col.header1;
    }
    if (lid < MAX_MANIFOLDS) {
        let cRaw = b5Col.mfColor[lid];
        b5Buck.mfColor[lid] = cRaw;
        if (lid < nMf) {
            let cClamped = min(cRaw, MAX_COLOR_CAP);
            b5Buck.keysA[lid] = (cClamped << 16u) | (lid & 0xFFFFu);
        }
    }
    if (lid < 68u) {
        b5Buck.colorStart[lid] = 0u;
        b5Buck.colorEnd[lid]   = 0u;
    }
    storageBarrier();

    // Even 4-pass radix sort: A->B->A->B->A strictly lands result in keysA
    for (var passIdx: u32 = 0u; passIdx < 4u; passIdx += 1u) {
        let shift = 16u + 4u * passIdx;
        let useA  = (passIdx & 1u) == 0u;
        let inR   = lid < nMf;
        var myKey: u32 = 0u; var myDig: u32 = 99u;
        if (inR) { myKey = select(b5Buck.keysB[lid], b5Buck.keysA[lid], useA); myDig = (myKey >> shift) & 0xFu; }
        var myLocalRank: u32 = 0u;
        for (var dg: u32 = 0u; dg < 16u; dg += 1u) {
            wgB5Scan[lid] = select(0u, 1u, inR && myDig == dg);
            var offR: u32 = 1u;
            for (var s: u32 = 128u; s > 0u; s = s >> 1u) {
                workgroupBarrier();
                if (lid < s) {
                    let ai = offR * (2u * lid + 1u) - 1u; let bi = offR * (2u * lid + 2u) - 1u;
                    wgB5Scan[bi] = wgB5Scan[bi] + wgB5Scan[ai];
                }
                offR = offR << 1u;
            }
            workgroupBarrier();
            if (lid == 0u) { wgB5DigCnt[dg] = wgB5Scan[255u]; wgB5Scan[255u] = 0u; }
            for (var s: u32 = 1u; s < 256u; s = s << 1u) {
                offR = offR >> 1u;
                workgroupBarrier();
                if (lid < s) {
                    let ai = offR * (2u * lid + 1u) - 1u; let bi = offR * (2u * lid + 2u) - 1u;
                    let tmp = wgB5Scan[ai]; wgB5Scan[ai] = wgB5Scan[bi]; wgB5Scan[bi] = wgB5Scan[bi] + tmp;
                }
            }
            workgroupBarrier();
            if (inR && myDig == dg) { myLocalRank = wgB5Scan[lid]; }
            workgroupBarrier();
        }
        if (lid == 0u) {
            var run: u32 = 0u;
            for (var dg: u32 = 0u; dg < 16u; dg += 1u) { wgB5DigOff[dg] = run; run += wgB5DigCnt[dg]; }
        }
        workgroupBarrier();
        if (inR) {
            let dst = wgB5DigOff[myDig] + myLocalRank;
            if (useA) { b5Buck.keysB[dst] = myKey; } else { b5Buck.keysA[dst] = myKey; }
        }
        storageBarrier();
    }

    if (lid < nMf) {
        let k = b5Buck.keysA[lid]; let c = k >> 16u;
        b5Buck.orderedManifolds[lid] = k & 0xFFFFu;
        if (lid == 0u || (b5Buck.keysA[lid - 1u] >> 16u) != c) { b5Buck.colorStart[c] = lid; }
        if (lid + 1u == nMf || (b5Buck.keysA[lid + 1u] >> 16u) != c) { b5Buck.colorEnd[c] = lid + 1u; }
    }
    storageBarrier();
    if (lid == 0u) {
        var totBucketed: u32 = 0u;
        let parLim = min(b5Buck.header0.x, MAX_COLOR_CAP);
        for (var c: u32 = 0u; c < parLim; c += 1u) {
            totBucketed += (b5Buck.colorEnd[c] - b5Buck.colorStart[c]);
        }
        totBucketed += (b5Buck.colorEnd[MAX_COLOR_CAP] - b5Buck.colorStart[MAX_COLOR_CAP]);
        b5Buck.header1.w = select(0u, 1u, totBucketed == nMf);
    }
}

// ==========================================================================
// STAGE B6 (Primary): Single-Workgroup 4-Phase Colored PGS Physics Solver
//                     (@GPH.FourPhaseDef, @GPH.UniformBarrier)
// External R: FrameParams, BodySoA_B, ManifoldBuf, ColorBuckets
// Iterative W (under standalone storageBarrier()): BodySoA_A, ManifoldBuf_out
// SHARED MEMORY: STRICTLY 4 BYTES (wgNumColors)!
// ==========================================================================
@group(0) @binding(0) var<uniform> b6Params: FrameParams;
@group(0) @binding(1) var<storage, read> b6BodiesIn: BodySoA;
@group(0) @binding(2) var<storage, read> b6MfsIn: ManifoldBuf;
@group(0) @binding(3) var<storage, read> b6Buckets: ColorBucketsBuf;
@group(0) @binding(4) var<storage, read_write> b6BodiesOut: BodySoA;
@group(0) @binding(5) var<storage, read_write> b6MfsOut: ManifoldBuf;

var<workgroup> wgNumColors: u32; // STRICTLY 4 BYTES!

fn b6_predict_body(b: u32, dt: f32, gravG: f32) {
    let m0   = b6BodiesOut.m[b];
    let w0   = b6BodiesOut.bE[b].xyz;
    let v0   = b6BodiesOut.bI[b].xyz;
    let role = u32(b6BodiesOut.bE[b].w + 0.5);
    b6BodiesOut.mPrev[b] = m0;
    if (role == 1u) {
        let vwNow  = unit_motor_apply_dir(m0, v0);
        let vwPred = vwNow + vec3<f32>(0.0, -gravG * dt, 0.0);
        let tTr    = make_translator(vwPred * dt);
        let cOut   = catto_gyro_omega(b6BodiesOut.iner[b], dt, vec3<f32>(0.0), w0);
        let wPred  = cOut.xyz;
        let uRot   = cayley_step(Bivector(wPred * dt, vec3<f32>(0.0)));
        let mPred  = motor_mul(tTr, motor_mul(m0, uRot));
        let vBody  = unit_motor_apply_dir(motor_rev(mPred), vwPred);
        b6BodiesOut.m[b]     = mPred;
        b6BodiesOut.bE[b]    = vec4<f32>(wPred, 1.0);
        b6BodiesOut.bI[b]    = vec4<f32>(vBody, 0.0);
        b6BodiesOut.bPreE[b] = vec4<f32>(wPred, 0.0);
        b6BodiesOut.bPreI[b] = vec4<f32>(vBody, 0.0);
    } else if (role == 2u) {
        // Kinematic CGA-IK tip advances smoothly along B_ik via exact RatAlg Cayley
        let mNext = motor_mul(m0, cayley_step(Bivector(w0 * dt, v0 * dt)));
        b6BodiesOut.m[b]     = mNext;
        b6BodiesOut.bPreE[b] = vec4<f32>(w0, 0.0);
        b6BodiesOut.bPreI[b] = vec4<f32>(v0, 0.0);
    } else {
        b6BodiesOut.bPreE[b] = vec4<f32>(0.0);
        b6BodiesOut.bPreI[b] = vec4<f32>(0.0);
    }
}

fn b6_reset_manifold(mi: u32, nB: u32) {
    let info = b6MfsOut.manifolds[mi].infoU;
    let iA = info.x; let iB = info.y; let nPts = min(info.z, 4u);
    let mA = b6BodiesOut.m[iA];
    let bA = Bivector(b6BodiesOut.bPreE[iA].xyz, b6BodiesOut.bPreI[iA].xyz);
    var mB = id_motor(); var bB = zero_biv();
    if (iB < nB) {
        mB = b6BodiesOut.m[iB];
        bB = Bivector(b6BodiesOut.bPreE[iB].xyz, b6BodiesOut.bPreI[iB].xyz);
    }
    let nW = unit_motor_apply_dir(mB, b6MfsOut.manifolds[mi].planeB.xyz);
    b6MfsOut.manifolds[mi].normW = vec4<f32>(nW, 0.0);
    for (var k: u32 = 0u; k < nPts; k += 1u) {
        let rA = b6MfsOut.manifolds[mi].pts[k].rA.xyz;
        let pAw = unit_motor_apply_point(mA, rA);
        let lW = make_ray_line(pAw, nW);
        let lA = unit_motor_pullback_line(mA, lW);
        let lB = unit_motor_pullback_line(mB, lW);
        let vnP = dual_pairing(bA, lA) - dual_pairing(bB, lB);
        b6MfsOut.manifolds[mi].pts[k].rA.w = 0.0;
        b6MfsOut.manifolds[mi].pts[k].aux  = vec4<f32>(vnP, 0.0, 0.0, 0.0);
    }
}

fn solve_manifold_position_xpbd(mi: u32, nB: u32, alphaT: f32, muS: f32) {
    let info  = b6MfsOut.manifolds[mi].infoU;
    let iA = info.x; let iB = info.y; let nPts = min(info.z, 4u);
    let hasB  = iB < nB;
    let dynB  = hasB && (u32(b6BodiesOut.bE[iB].w + 0.5) == 1u);
    let piB   = b6MfsOut.manifolds[mi].planeB;
    let nBVec = piB.xyz;
    let invA  = b6BodiesOut.invIner[iA];
    var invB  = vec4<f32>(0.0); var mB = id_motor(); var mBPrev = id_motor();
    if (hasB) {
        mB = b6BodiesOut.m[iB]; mBPrev = b6BodiesOut.mPrev[iB];
        if (dynB) { invB = b6BodiesOut.invIner[iB]; }
    }
    var mA     = b6BodiesOut.m[iA];
    let mAPrev = b6BodiesOut.mPrev[iA];
    let mBRev  = motor_rev(mB);
    let nW0    = unit_motor_apply_dir(mB, nBVec);
    let tRef   = select(vec3<f32>(1.0, 0.0, 0.0), vec3<f32>(0.0, 1.0, 0.0), abs(nW0.y) < 0.9);
    let t1W    = normalize(cross(tRef, nW0));
    let t2W    = cross(nW0, t1W);

    var rAs: array<vec3<f32>, 4>; var g0s: array<f32, 4>;
    var lnAs: array<Bivector, 4>; var lnBs: array<Bivector, 4>;
    var vnAs: array<Bivector, 4>; var vnBs: array<Bivector, 4>;
    var wNAs: array<f32, 4>;      var wNBs: array<f32, 4>;
    var lt1As: array<Bivector, 4>; var lt1Bs: array<Bivector, 4>;
    var vt1As: array<Bivector, 4>; var vt1Bs: array<Bivector, 4>; var wT1s: array<f32, 4>;
    var lt2As: array<Bivector, 4>; var lt2Bs: array<Bivector, 4>;
    var vt2As: array<Bivector, 4>; var vt2Bs: array<Bivector, 4>; var wT2s: array<f32, 4>;
    var s10s: array<f32, 4>; var s20s: array<f32, 4>;
    var lamNs: array<f32, 4> = array<f32, 4>(0.0, 0.0, 0.0, 0.0);
    var lamT2: array<vec2<f32>, 4>;
    var penMf: f32 = 0.0;

    for (var k: u32 = 0u; k < nPts; k += 1u) {
        let rA = b6MfsOut.manifolds[mi].pts[k].rA.xyz;
        rAs[k] = rA; lamT2[k] = vec2<f32>(0.0, 0.0);
        let pAw = unit_motor_apply_point(mA, rA);
        let g0  = speculative_gap(mA, mB, piB, rA);
        g0s[k]  = g0; penMf = max(penMf, max(0.0, -g0));
        let pAPrev = unit_motor_apply_point(mAPrev, rA);
        let rBCur  = unit_motor_apply_point(mBRev, pAw);
        let pBPrev = unit_motor_apply_point(mBPrev, rBCur);
        let dp0 = pBPrev - pAPrev;
        s10s[k] = dot(dp0, t1W); s20s[k] = dot(dp0, t2W);
        let lW  = make_ray_line(pAw, nW0);
        let lA  = unit_motor_pullback_line(mA, lW); let lB = unit_motor_pullback_line(mB, lW);
        lnAs[k] = lA; lnBs[k] = lB;
        vnAs[k] = apply_inv_inertia_inv(invA, lA); vnBs[k] = apply_inv_inertia_inv(invB, lB);
        wNAs[k] = dual_pairing(vnAs[k], lA); wNBs[k] = dual_pairing(vnBs[k], lB);
        let lt1W = make_ray_line(pAw, t1W);
        let lt1A = unit_motor_pullback_line(mA, lt1W); let lt1B = unit_motor_pullback_line(mB, lt1W);
        lt1As[k] = lt1A; lt1Bs[k] = lt1B;
        vt1As[k] = apply_inv_inertia_inv(invA, lt1A); vt1Bs[k] = apply_inv_inertia_inv(invB, lt1B);
        wT1s[k]  = max(dual_pairing(vt1As[k], lt1A) + dual_pairing(vt1Bs[k], lt1B), 1e-8);
        let lt2W = make_ray_line(pAw, t2W);
        let lt2A = unit_motor_pullback_line(mA, lt2W); let lt2B = unit_motor_pullback_line(mB, lt2W);
        lt2As[k] = lt2A; lt2Bs[k] = lt2B;
        vt2As[k] = apply_inv_inertia_inv(invA, lt2A); vt2Bs[k] = apply_inv_inertia_inv(invB, lt2B);
        wT2s[k]  = max(dual_pairing(vt2As[k], lt2A) + dual_pairing(vt2Bs[k], lt2B), 1e-8);
    }

    let microN = select(12u, 1u, nPts <= 1u);
    var dBA = zero_biv(); var dBB = zero_biv();
    for (var it: u32 = 0u; it < microN; it += 1u) {
        let rev = (it & 1u) == 1u;
        for (var kk: u32 = 0u; kk < nPts; kk += 1u) {
            let k = select(kk, (nPts - 1u) - kk, rev);
            let g = g0s[k] + dual_pairing(dBA, lnAs[k]) - dual_pairing(dBB, lnBs[k]);
            let xRes = xpbd_normal_delta(g, lamNs[k], wNAs[k], wNBs[k], alphaT);
            lamNs[k] = xRes.x; let dLam = xRes.y;
            if (dLam != 0.0) {
                dBA = biv_add(dBA, biv_scale( dLam, vnAs[k]));
                if (dynB) { dBB = biv_add(dBB, biv_scale(-dLam, vnBs[k])); }
            }
        }
    }
    let dBANorm = dBA; let dBBNorm = dBB; var lamNsNorm = lamNs;
    var sumLamN: f32 = 0.0; var maxInitSlip: f32 = 0.0;
    for (var k: u32 = 0u; k < nPts; k += 1u) {
        sumLamN += lamNs[k];
        if (lamNs[k] > 0.0) {
            let s1 = s10s[k] + dual_pairing(dBA, lt1As[k]) - dual_pairing(dBB, lt1Bs[k]);
            let s2 = s20s[k] + dual_pairing(dBA, lt2As[k]) - dual_pairing(dBB, lt2Bs[k]);
            maxInitSlip = max(maxInitSlip, sqrt(s1 * s1 + s2 * s2));
        }
    }
    var isStkMf: bool = false;
    if (sumLamN > 0.0) {
        for (var it: u32 = 0u; it < microN; it += 1u) {
            let rev = (it & 1u) == 1u;
            for (var kk: u32 = 0u; kk < nPts; kk += 1u) {
                let k = select(kk, (nPts - 1u) - kk, rev);
                let lOld = lamT2[k]; var lNew = vec2<f32>(0.0);
                if (lamNs[k] > 0.0) {
                    let s1 = s10s[k] + dual_pairing(dBA, lt1As[k]) - dual_pairing(dBB, lt1Bs[k]);
                    let s2 = s20s[k] + dual_pairing(dBA, lt2As[k]) - dual_pairing(dBB, lt2Bs[k]);
                    let lTry = lOld + vec2<f32>(s1 / wT1s[k], s2 / wT2s[k]);
                    let lLim = (1.02 * muS) * lamNs[k];
                    let n2 = dot(lTry, lTry);
                    lNew = select(lTry, lTry * (lLim / sqrt(max(n2, 1e-18))), n2 > lLim * lLim && n2 > 1e-18);
                }
                let dL = lNew - lOld; lamT2[k] = lNew;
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
                let k = select(kk, (nPts - 1u) - kk, rev);
                let g = g0s[k] + dual_pairing(dBA, lnAs[k]) - dual_pairing(dBB, lnBs[k]);
                let xRes = xpbd_normal_delta(g, lamNs[k], wNAs[k], wNBs[k], alphaT);
                lamNs[k] = xRes.x; let dLam = xRes.y;
                if (dLam != 0.0) {
                    dBA = biv_add(dBA, biv_scale( dLam, vnAs[k]));
                    if (dynB) { dBB = biv_add(dBB, biv_scale(-dLam, vnBs[k])); }
                }
            }
        }
        var maxRemSlip: f32 = 0.0; var sumLamNTry: f32 = 0.0; var sumLamT2 = vec2<f32>(0.0);
        for (var k: u32 = 0u; k < nPts; k += 1u) {
            if (lamNs[k] <= 0.0) { continue; }
            sumLamNTry += lamNs[k]; sumLamT2 += lamT2[k];
            let s1 = s10s[k] + dual_pairing(dBA, lt1As[k]) - dual_pairing(dBB, lt1Bs[k]);
            let s2 = s20s[k] + dual_pairing(dBA, lt2As[k]) - dual_pairing(dBB, lt2Bs[k]);
            maxRemSlip = max(maxRemSlip, sqrt(s1 * s1 + s2 * s2));
        }
        let withinCone = (sqrt(max(0.0, dot(sumLamT2, sumLamT2))) <= muS * sumLamNTry * 1.002) || (maxInitSlip <= SLIP_EPS);
        let stickTol   = max(2.5e-6, 0.06 * maxInitSlip);
        isStkMf        = (maxRemSlip <= stickTol) && withinCone;
        if (!isStkMf) {
            dBA = dBANorm; dBB = dBBNorm; lamNs = lamNsNorm;
            for (var k: u32 = 0u; k < nPts; k += 1u) { lamT2[k] = vec2<f32>(0.0); }
        }
    }

    mA = motor_mul(mA, cayley_step(dBA));
    b6BodiesOut.m[iA] = mA;
    if (dynB) { mB = motor_mul(mB, cayley_step(dBB)); b6BodiesOut.m[iB] = mB; }
    b6MfsOut.manifolds[mi].normW = vec4<f32>(unit_motor_apply_dir(mB, nBVec), max(b6MfsOut.manifolds[mi].normW.w, penMf));
    for (var k: u32 = 0u; k < nPts; k += 1u) {
        let rA    = rAs[k];
        let pAEnd = unit_motor_apply_point(mA, rA);
        let gEnd  = speculative_gap(mA, mB, piB, rA);
        let lamT  = sqrt(max(0.0, dot(lamT2[k], lamT2[k])));
        b6MfsOut.manifolds[mi].pts[k].rA.w  = lamNs[k];
        b6MfsOut.manifolds[mi].pts[k].wPos  = vec4<f32>(pAEnd, gEnd);
        b6MfsOut.manifolds[mi].pts[k].aux.y = lamT;
        b6MfsOut.manifolds[mi].pts[k].aux.z = select(0.0, 1.0, isStkMf && lamNs[k] > 0.0);
    }
}

fn study_cleanup_and_log_vel_recovery(b: u32, dt: f32) {
    let role = u32(b6BodiesOut.bE[b].w + 0.5);
    if (role == 2u) {
        // Keep kinematic IK tip Motor strictly on Spin(3,0,1) without overwriting frame-constant B_ik
        b6BodiesOut.m[b] = spin_normalize(b6BodiesOut.m[b]);
        return;
    }
    if (role != 1u) { return; }
    let mCur = b6BodiesOut.m[b];
    let sn   = study_norm(mCur);
    b6BodiesOut.bPreE[b].w = max(b6BodiesOut.bPreE[b].w, abs(sn.x - 1.0) + abs(sn.y));
    let mClean = spin_normalize(mCur);
    let bRec   = vel_recovery(dt, b6BodiesOut.mPrev[b], mClean);
    b6BodiesOut.m[b]  = mClean;
    b6BodiesOut.bE[b] = vec4<f32>(bRec.e, 1.0);
    b6BodiesOut.bI[b] = vec4<f32>(bRec.i, 0.0);
}

fn solve_manifold_velocity_dissip(mi: u32, nB: u32, dt: f32, restE: f32, muK: f32, muS: f32, gravG: f32) {
    let info = b6MfsOut.manifolds[mi].infoU;
    let iA = info.x; let iB = info.y; let nPts = min(info.z, 4u);
    let hasB = iB < nB; let dynB = hasB && (u32(b6BodiesOut.bE[iB].w + 0.5) == 1u);
    let mA = b6BodiesOut.m[iA]; let invA = b6BodiesOut.invIner[iA];
    var mB = id_motor(); var invB = vec4<f32>(0.0); var bB = zero_biv();
    if (hasB) {
        mB = b6BodiesOut.m[iB];
        bB = Bivector(b6BodiesOut.bE[iB].xyz, b6BodiesOut.bI[iB].xyz);
        if (dynB) { invB = b6BodiesOut.invIner[iB]; }
    }
    var bA = Bivector(b6BodiesOut.bE[iA].xyz, b6BodiesOut.bI[iA].xyz);
    let nW = unit_motor_apply_dir(mB, b6MfsOut.manifolds[mi].planeB.xyz);
    var minJR: f32 = 0.0;
    let restThr = 2.0 * gravG * dt;

    if (nPts <= 1u) {
        for (var k: u32 = 0u; k < nPts; k += 1u) {
            let lamN = b6MfsOut.manifolds[mi].pts[k].rA.w;
            if (lamN <= 0.0) { continue; }
            let rA = b6MfsOut.manifolds[mi].pts[k].rA.xyz;
            let vnPre = b6MfsOut.manifolds[mi].pts[k].aux.x;
            let pAw = unit_motor_apply_point(mA, rA);
            let lW = make_ray_line(pAw, nW);
            let lA = unit_motor_pullback_line(mA, lW); let lB = unit_motor_pullback_line(mB, lW);
            let wA = effective_inv_mass_inv(invA, lA); let wB = effective_inv_mass_inv(invB, lB);
            let vn = dual_pairing(bA, lA) - dual_pairing(bB, lB);
            let jR = one_sided_restitution_j(lamN, vnPre, vn, restE, gravG, dt, wA, wB);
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
                let lamN = b6MfsOut.manifolds[mi].pts[k].rA.w;
                if (lamN <= 0.0) { continue; }
                let rA = b6MfsOut.manifolds[mi].pts[k].rA.xyz;
                let vnPre = b6MfsOut.manifolds[mi].pts[k].aux.x;
                let pAw = unit_motor_apply_point(mA, rA);
                let lW = make_ray_line(pAw, nW);
                let lA = unit_motor_pullback_line(mA, lW); let lB = unit_motor_pullback_line(mB, lW);
                let wA = effective_inv_mass_inv(invA, lA); let wB = effective_inv_mass_inv(invB, lB);
                let vn = dual_pairing(bA, lA) - dual_pairing(bB, lB);
                let eEff = select(restE, 0.0, abs(vnPre) <= restThr);
                let vTarg = max(0.0, -eEff * vnPre);
                let rOut = xpbd_normal_delta(vn - vTarg, jAcc[k], wA, wB, 0.0);
                jAcc[k] = rOut.x; let dJ = rOut.y;
                if (dJ != 0.0) {
                    bA = biv_add(bA, biv_scale( dJ, apply_inv_inertia_inv(invA, lA)));
                    if (dynB) { bB = biv_add(bB, biv_scale(-dJ, apply_inv_inertia_inv(invB, lB))); }
                }
            }
        }
        for (var k: u32 = 0u; k < nPts; k += 1u) { minJR = min(minJR, jAcc[k]); }
    }

    var allStickRest = true; var anyAct = false;
    for (var k: u32 = 0u; k < nPts; k += 1u) {
        let lamN = b6MfsOut.manifolds[mi].pts[k].rA.w;
        let isStk = b6MfsOut.manifolds[mi].pts[k].aux.z > 0.5;
        let vnPre = b6MfsOut.manifolds[mi].pts[k].aux.x;
        if (lamN > 0.0) { anyAct = true; if (!isStk || abs(vnPre) > restThr) { allStickRest = false; } }
    }
    if (anyAct && allStickRest) {
        for (var sIt: u32 = 0u; sIt < 4u; sIt += 1u) {
            for (var k: u32 = 0u; k < nPts; k += 1u) {
                let lamN = b6MfsOut.manifolds[mi].pts[k].rA.w;
                if (lamN <= 0.0) { continue; }
                let rA = b6MfsOut.manifolds[mi].pts[k].rA.xyz;
                let pAw = unit_motor_apply_point(mA, rA);
                let lW = make_ray_line(pAw, nW);
                let lA = unit_motor_pullback_line(mA, lW); let lB = unit_motor_pullback_line(mB, lW);
                let wN = effective_inv_mass_inv(invA, lA) + effective_inv_mass_inv(invB, lB);
                let vnC = dual_pairing(bA, lA) - dual_pairing(bB, lB);
                if (abs(vnC) < 5e-3 && wN > 1e-8) {
                    let jN = -vnC / wN;
                    bA = biv_add(bA, biv_scale( jN, apply_inv_inertia_inv(invA, lA)));
                    if (dynB) { bB = biv_add(bB, biv_scale(-jN, apply_inv_inertia_inv(invB, lB))); }
                }
                let rBCur = unit_motor_apply_point(motor_rev(mB), pAw);
                let vRel  = point_vel_world(mA, bA, rA) - select(vec3<f32>(0.0), point_vel_world(mB, bB, rBCur), hasB);
                let vT    = vRel - nW * dot(vRel, nW); let vtL2 = dot(vT, vT);
                if (vtL2 > SLIP_EPS * SLIP_EPS) {
                    let vtLen = sqrt(vtL2); let ltW = make_ray_line(pAw, vT / vtLen);
                    let ltA = unit_motor_pullback_line(mA, ltW); let ltB = unit_motor_pullback_line(mB, ltW);
                    let wtSum = effective_inv_mass_inv(invA, ltA) + effective_inv_mass_inv(invB, ltB);
                    let jt = min(muS * (lamN / dt), vtLen / max(wtSum, 1e-8));
                    bA = biv_add(bA, biv_scale(-jt, apply_inv_inertia_inv(invA, ltA)));
                    if (dynB) { bB = biv_add(bB, biv_scale( jt, apply_inv_inertia_inv(invB, ltB))); }
                }
            }
        }
    }
    for (var k: u32 = 0u; k < nPts; k += 1u) {
        let lamN = b6MfsOut.manifolds[mi].pts[k].rA.w;
        let isStk = b6MfsOut.manifolds[mi].pts[k].aux.z > 0.5;
        if (lamN <= 0.0 || isStk) { continue; }
        let rA = b6MfsOut.manifolds[mi].pts[k].rA.xyz;
        let pAw = unit_motor_apply_point(mA, rA);
        let rBCur = unit_motor_apply_point(motor_rev(mB), pAw);
        let vRel  = point_vel_world(mA, bA, rA) - select(vec3<f32>(0.0), point_vel_world(mB, bB, rBCur), hasB);
        let vT    = vRel - nW * dot(vRel, nW); let vtL2 = dot(vT, vT);
        if (vtL2 > SLIP_EPS * SLIP_EPS) {
            let vtLen = sqrt(vtL2); let ltW = make_ray_line(pAw, vT / vtLen);
            let ltA = unit_motor_pullback_line(mA, ltW); let ltB = unit_motor_pullback_line(mB, ltW);
            let wtSum = effective_inv_mass_inv(invA, ltA) + effective_inv_mass_inv(invB, ltB);
            let jt = min(muK * (lamN / dt), vtLen / max(wtSum, 1e-8));
            bA = biv_add(bA, biv_scale(-jt, apply_inv_inertia_inv(invA, ltA)));
            if (dynB) { bB = biv_add(bB, biv_scale( jt, apply_inv_inertia_inv(invB, ltB))); }
        }
    }
    b6BodiesOut.bE[iA] = vec4<f32>(bA.e, 1.0);
    b6BodiesOut.bI[iA] = vec4<f32>(bA.i, 0.0);
    if (dynB) { b6BodiesOut.bE[iB] = vec4<f32>(bB.e, 1.0); b6BodiesOut.bI[iB] = vec4<f32>(bB.i, 0.0); }
    b6MfsOut.manifolds[mi].pts[0u].aux.w = min(b6MfsOut.manifolds[mi].pts[0u].aux.w, minJR);
}

@compute @workgroup_size(256, 1, 1)
fn stage_b6_fourphase_solve(@builtin(local_invocation_index) lid: u32) {
    // Initialize BodySoA_A <- BodySoA_B and ManifoldBuf_out <- ManifoldBuf in parallel
    if (lid == 0u) {
        b6BodiesOut.metaU       = b6BodiesIn.metaU;
        b6BodiesOut.camMotor    = b6BodiesIn.camMotor;
        b6BodiesOut.camRev      = b6BodiesIn.camRev;
        b6BodiesOut.camPosFocal = b6BodiesIn.camPosFocal;
        b6BodiesOut.lightPos    = b6BodiesIn.lightPos;
        b6BodiesOut.lightCol    = b6BodiesIn.lightCol;
        b6BodiesOut.ikState0    = b6BodiesIn.ikState0;
        b6BodiesOut.ikState1    = b6BodiesIn.ikState1;
        b6MfsOut.header         = b6MfsIn.header;
        wgNumColors             = min(b6Buckets.header0.x, MAX_COLOR_CAP);
    }
    if (lid < 4u) {
        b6BodiesOut.ikJoints[lid] = b6BodiesIn.ikJoints[lid];
    }
    if (lid < MAX_BODIES) {
        b6BodiesOut.m[lid]        = b6BodiesIn.m[lid];
        b6BodiesOut.mPrev[lid]    = b6BodiesIn.mPrev[lid];
        b6BodiesOut.bE[lid]       = b6BodiesIn.bE[lid];
        b6BodiesOut.bI[lid]       = b6BodiesIn.bI[lid];
        b6BodiesOut.bPreE[lid]    = b6BodiesIn.bPreE[lid];
        b6BodiesOut.bPreI[lid]    = b6BodiesIn.bPreI[lid];
        b6BodiesOut.halfExt[lid]  = b6BodiesIn.halfExt[lid];
        b6BodiesOut.iner[lid]     = b6BodiesIn.iner[lid];
        b6BodiesOut.invIner[lid]  = b6BodiesIn.invIner[lid];
        b6BodiesOut.albedoRg[lid] = b6BodiesIn.albedoRg[lid];
        b6BodiesOut.matExtra[lid] = b6BodiesIn.matExtra[lid];
    }
    let nMf = min(b6MfsIn.header.x, MAX_MANIFOLDS);
    if (lid < nMf) {
        b6MfsOut.manifolds[lid] = b6MfsIn.manifolds[lid];
    }
    storageBarrier();

    // Promote dynamic numColors to WGSL uniform value using STRICTLY 4 BYTES!
    let numColors = workgroupUniformLoad(&wgNumColors);
    let flags     = b6Params.u1.w;
    let isPaused  = (flags & 16u) != 0u;
    let doStep    = (flags & 32u) != 0u;
    if (isPaused || !doStep) { return; } // Uniform early exit AFTER BodySoA_A sync!

    let nSub    = clamp(b6Params.u2.y, 1u, 16u);
    let frameDt = clamp(b6Params.f0.x, 0.004, 0.033);
    let alphaC  = clamp(b6Params.f1.x, 0.0, 0.05);
    let muS     = clamp(b6Params.f1.y, 0.0, 1.5);
    let muK     = clamp(b6Params.f1.z, 0.0, 1.5);
    let restE   = clamp(b6Params.f1.w, 0.0, 1.0);
    let gravG   = clamp(b6Params.f2.x, 0.5, 15.0);
    let dt      = frameDt / f32(nSub);
    let alphaT  = alphaC / (dt * dt);
    let nB      = min(b6BodiesOut.metaU.x, MAX_BODIES);

    for (var sub: u32 = 0u; sub < nSub; sub += 1u) {
        for (var b: u32 = lid; b < nB; b += WORKGROUP_SIZE) { b6_predict_body(b, dt, gravG); }
        storageBarrier();
        for (var m: u32 = lid; m < nMf; m += WORKGROUP_SIZE) { b6_reset_manifold(m, nB); }
        storageBarrier();

        for (var c: u32 = 0u; c < numColors; c += 1u) {
            let cSt = b6Buckets.colorStart[c]; let cEn = b6Buckets.colorEnd[c];
            for (var idx: u32 = cSt + lid; idx < cEn; idx += WORKGROUP_SIZE) {
                solve_manifold_position_xpbd(b6Buckets.orderedManifolds[idx], nB, alphaT, muS);
            }
            storageBarrier();
        }
        if (lid == 0u) {
            for (var idx: u32 = b6Buckets.colorStart[MAX_COLOR_CAP]; idx < b6Buckets.colorEnd[MAX_COLOR_CAP]; idx += 1u) {
                solve_manifold_position_xpbd(b6Buckets.orderedManifolds[idx], nB, alphaT, muS);
            }
        }
        storageBarrier();

        for (var b: u32 = lid; b < nB; b += WORKGROUP_SIZE) { study_cleanup_and_log_vel_recovery(b, dt); }
        storageBarrier();

        for (var c: u32 = 0u; c < numColors; c += 1u) {
            let cSt = b6Buckets.colorStart[c]; let cEn = b6Buckets.colorEnd[c];
            for (var idx: u32 = cSt + lid; idx < cEn; idx += WORKGROUP_SIZE) {
                solve_manifold_velocity_dissip(b6Buckets.orderedManifolds[idx], nB, dt, restE, muK, muS, gravG);
            }
            storageBarrier();
        }
        if (lid == 0u) {
            for (var idx: u32 = b6Buckets.colorStart[MAX_COLOR_CAP]; idx < b6Buckets.colorEnd[MAX_COLOR_CAP]; idx += 1u) {
                solve_manifold_velocity_dissip(b6Buckets.orderedManifolds[idx], nB, dt, restE, muK, muS, gravG);
            }
        }
        storageBarrier();
    }
    if (lid == 0u) {
        b6BodiesOut.ikState0.y = b6BodiesOut.ikState0.y + frameDt;
    }
}

// ==========================================================================
// STAGE B6 (Contrast): Zero-Atomic CSR-Gather Parallel Jacobi Kernel
// ==========================================================================
@group(0) @binding(0) var<uniform> b6jParams: FrameParams;
@group(0) @binding(1) var<storage, read> b6jBodiesIn: BodySoA;
@group(0) @binding(2) var<storage, read> b6jMfsIn: ManifoldBuf;
@group(0) @binding(3) var<storage, read> b6jCSR: CSRBuf;
@group(0) @binding(4) var<storage, read_write> b6jBodiesOut: BodySoA;
@group(0) @binding(5) var<storage, read_write> b6jMfsOut: ManifoldBuf;

var<workgroup> wgB6JacDiv: array<u32, 256>; // 1,024 B divergence safety guard

@compute @workgroup_size(256, 1, 1)
fn stage_b6_jacobi_csr(@builtin(local_invocation_index) lid: u32) {
    if (lid == 0u) {
        b6jBodiesOut.metaU       = b6jBodiesIn.metaU;
        b6jBodiesOut.camMotor    = b6jBodiesIn.camMotor;
        b6jBodiesOut.camRev      = b6jBodiesIn.camRev;
        b6jBodiesOut.camPosFocal = b6jBodiesIn.camPosFocal;
        b6jBodiesOut.lightPos    = b6jBodiesIn.lightPos;
        b6jBodiesOut.lightCol    = b6jBodiesIn.lightCol;
        b6jBodiesOut.ikState0    = b6jBodiesIn.ikState0;
        b6jBodiesOut.ikState1    = b6jBodiesIn.ikState1;
        b6jMfsOut.header         = b6jMfsIn.header;
    }
    if (lid < 4u) { b6jBodiesOut.ikJoints[lid] = b6jBodiesIn.ikJoints[lid]; }
    if (lid < MAX_BODIES) {
        b6jBodiesOut.m[lid]        = b6jBodiesIn.m[lid];
        b6jBodiesOut.mPrev[lid]    = b6jBodiesIn.mPrev[lid];
        b6jBodiesOut.bE[lid]       = b6jBodiesIn.bE[lid];
        b6jBodiesOut.bI[lid]       = b6jBodiesIn.bI[lid];
        b6jBodiesOut.bPreE[lid]    = b6jBodiesIn.bPreE[lid];
        b6jBodiesOut.bPreI[lid]    = b6jBodiesIn.bPreI[lid];
        b6jBodiesOut.halfExt[lid]  = b6jBodiesIn.halfExt[lid];
        b6jBodiesOut.iner[lid]     = b6jBodiesIn.iner[lid];
        b6jBodiesOut.invIner[lid]  = b6jBodiesIn.invIner[lid];
        b6jBodiesOut.albedoRg[lid] = b6jBodiesIn.albedoRg[lid];
        b6jBodiesOut.matExtra[lid] = b6jBodiesIn.matExtra[lid];
    }
    let nMf = min(b6jMfsIn.header.x, MAX_MANIFOLDS);
    if (lid < nMf) { b6jMfsOut.manifolds[lid] = b6jMfsIn.manifolds[lid]; }
    storageBarrier();

    let flags    = b6jParams.u1.w;
    let isPaused = (flags & 16u) != 0u;
    let doStep   = (flags & 32u) != 0u;
    if (isPaused || !doStep) { return; }

    let nSub    = clamp(b6jParams.u2.y, 1u, 16u);
    let frameDt = clamp(b6jParams.f0.x, 0.004, 0.033);
    let alphaC  = clamp(b6jParams.f1.x, 0.0, 0.05);
    let muK     = clamp(b6jParams.f1.z, 0.0, 1.5);
    let restE   = clamp(b6jParams.f1.w, 0.0, 1.0);
    let gravG   = clamp(b6jParams.f2.x, 0.5, 15.0);
    let omega   = clamp(b6jParams.f2.y, 0.05, 1.0);
    let dt      = frameDt / f32(nSub);
    let alphaT  = alphaC / (dt * dt);
    let nB      = min(b6jBodiesOut.metaU.x, MAX_BODIES);
    var diverged: bool = b6jBodiesOut.ikState1.z > 0.5;

    for (var sub: u32 = 0u; sub < nSub; sub += 1u) {
        var myDiv: u32 = select(0u, 1u, diverged);
        if (lid < nB && u32(b6jBodiesOut.bE[lid].w + 0.5) == 1u) {
            let pC = unit_motor_apply_point(b6jBodiesOut.m[lid], vec3<f32>(0.0));
            let sn = study_norm(b6jBodiesOut.m[lid]);
            if (!(abs(pC.x) < 22.0 && abs(pC.y) < 22.0 && abs(pC.z) < 22.0) || !(sn.x > 1e-4 && sn.x < 1e4)) {
                myDiv = 1u;
            }
        }
        wgB6JacDiv[lid] = myDiv;
        for (var s: u32 = 128u; s > 0u; s = s >> 1u) {
            workgroupBarrier();
            if (lid < s) { wgB6JacDiv[lid] = wgB6JacDiv[lid] | wgB6JacDiv[lid + s]; }
        }
        let anyDiv = workgroupUniformLoad(&wgB6JacDiv[0]);
        if (anyDiv != 0u) {
            if (lid == 0u) { b6jBodiesOut.ikState1.z = 1.0; }
            diverged = true;
            break;
        }

        for (var b: u32 = lid; b < nB; b += WORKGROUP_SIZE) {
            let m0 = b6jBodiesOut.m[b]; let w0 = b6jBodiesOut.bE[b].xyz; let v0 = b6jBodiesOut.bI[b].xyz;
            let role = u32(b6jBodiesOut.bE[b].w + 0.5);
            b6jBodiesOut.mPrev[b] = m0;
            if (role == 1u) {
                let vwPred = unit_motor_apply_dir(m0, v0) + vec3<f32>(0.0, -gravG * dt, 0.0);
                let wPred  = catto_gyro_omega(b6jBodiesOut.iner[b], dt, vec3<f32>(0.0), w0).xyz;
                let mPred  = motor_mul(make_translator(vwPred * dt), motor_mul(m0, cayley_step(Bivector(wPred * dt, vec3<f32>(0.0)))));
                let vBody  = unit_motor_apply_dir(motor_rev(mPred), vwPred);
                b6jBodiesOut.m[b]     = mPred;
                b6jBodiesOut.bE[b]    = vec4<f32>(wPred, 1.0);
                b6jBodiesOut.bI[b]    = vec4<f32>(vBody, 0.0);
                b6jBodiesOut.bPreE[b] = vec4<f32>(wPred, 0.0);
                b6jBodiesOut.bPreI[b] = vec4<f32>(vBody, 0.0);
            } else if (role == 2u) {
                b6jBodiesOut.m[b]     = motor_mul(m0, cayley_step(Bivector(w0 * dt, v0 * dt)));
                b6jBodiesOut.bPreE[b] = vec4<f32>(w0, 0.0);
                b6jBodiesOut.bPreI[b] = vec4<f32>(v0, 0.0);
            }
        }
        storageBarrier();

        for (var mi: u32 = lid; mi < nMf; mi += WORKGROUP_SIZE) {
            let info = b6jMfsOut.manifolds[mi].infoU;
            let iA = info.x; let iB = info.y; let nPts = min(info.z, 4u);
            let hasB = iB < nB; let dynB = hasB && (u32(b6jBodiesOut.bE[iB].w + 0.5) == 1u);
            let mA = b6jBodiesOut.m[iA]; let invA = b6jBodiesOut.invIner[iA];
            var mB = id_motor(); var invB = vec4<f32>(0.0); var bB = zero_biv();
            if (hasB) { mB = b6jBodiesOut.m[iB]; bB = Bivector(b6jBodiesOut.bPreE[iB].xyz, b6jBodiesOut.bPreI[iB].xyz); if (dynB) { invB = b6jBodiesOut.invIner[iB]; } }
            let bA = Bivector(b6jBodiesOut.bPreE[iA].xyz, b6jBodiesOut.bPreI[iA].xyz);
            let piB = b6jMfsOut.manifolds[mi].planeB; let nW = unit_motor_apply_dir(mB, piB.xyz);
            var accA = zero_biv(); var accB = zero_biv(); var penM: f32 = 0.0;
            for (var k: u32 = 0u; k < nPts; k += 1u) {
                let rA = b6jMfsOut.manifolds[mi].pts[k].rA.xyz;
                let g  = speculative_gap(mA, mB, piB, rA); penM = max(penM, max(0.0, -g));
                let pAw = unit_motor_apply_point(mA, rA); let lW = make_ray_line(pAw, nW);
                let lA = unit_motor_pullback_line(mA, lW); let lB = unit_motor_pullback_line(mB, lW);
                let wA = effective_inv_mass_inv(invA, lA); let wB = effective_inv_mass_inv(invB, lB);
                let vnP = dual_pairing(bA, lA) - dual_pairing(bB, lB);
                let xRes = xpbd_normal_delta(g, 0.0, wA, wB, alphaT); let dLam = xRes.y;
                accA = biv_add(accA, biv_scale( dLam, apply_inv_inertia_inv(invA, lA)));
                if (dynB) { accB = biv_add(accB, biv_scale(-dLam, apply_inv_inertia_inv(invB, lB))); }
                b6jMfsOut.manifolds[mi].pts[k].rA.w = xRes.x;
                b6jMfsOut.manifolds[mi].pts[k].wPos = vec4<f32>(pAw, g);
                b6jMfsOut.manifolds[mi].pts[k].aux  = vec4<f32>(vnP, 0.0, 0.0, 0.0);
            }
            b6jMfsOut.manifolds[mi].normW = vec4<f32>(nW, max(b6jMfsOut.manifolds[mi].normW.w, penM));
            b6jMfsOut.jacDeltaAE[mi] = vec4<f32>(accA.e, 0.0); b6jMfsOut.jacDeltaAI[mi] = vec4<f32>(accA.i, 0.0);
            b6jMfsOut.jacDeltaBE[mi] = vec4<f32>(accB.e, 0.0); b6jMfsOut.jacDeltaBI[mi] = vec4<f32>(accB.i, 0.0);
        }
        storageBarrier();

        for (var b: u32 = lid; b < nB; b += WORKGROUP_SIZE) {
            if (u32(b6jBodiesOut.bE[b].w + 0.5) != 1u) { continue; }
            var sumE = vec3<f32>(0.0); var sumI = vec3<f32>(0.0);
            for (var k: u32 = b6jCSR.incStart[b]; k < b6jCSR.incEnd[b]; k += 1u) {
                let mi = b6jCSR.csrManifolds[k];
                if (b6jMfsOut.manifolds[mi].infoU.x == b) {
                    sumE += b6jMfsOut.jacDeltaAE[mi].xyz; sumI += b6jMfsOut.jacDeltaAI[mi].xyz;
                } else {
                    sumE += b6jMfsOut.jacDeltaBE[mi].xyz; sumI += b6jMfsOut.jacDeltaBI[mi].xyz;
                }
            }
            b6jBodiesOut.m[b] = motor_mul(b6jBodiesOut.m[b], cayley_step(Bivector(omega * sumE, omega * sumI)));
        }
        storageBarrier();

        for (var b: u32 = lid; b < nB; b += WORKGROUP_SIZE) {
            let role = u32(b6jBodiesOut.bE[b].w + 0.5);
            if (role == 2u) {
                b6jBodiesOut.m[b] = spin_normalize(b6jBodiesOut.m[b]);
                continue;
            }
            if (role != 1u) { continue; }
            let mCur = b6jBodiesOut.m[b]; let sn = study_norm(mCur);
            b6jBodiesOut.bPreE[b].w = max(b6jBodiesOut.bPreE[b].w, abs(sn.x - 1.0) + abs(sn.y));
            let mClean = spin_normalize(mCur); let bRec = vel_recovery(dt, b6jBodiesOut.mPrev[b], mClean);
            b6jBodiesOut.m[b] = mClean; b6jBodiesOut.bE[b] = vec4<f32>(bRec.e, 1.0); b6jBodiesOut.bI[b] = vec4<f32>(bRec.i, 0.0);
        }
        storageBarrier();

        for (var mi: u32 = lid; mi < nMf; mi += WORKGROUP_SIZE) {
            let info = b6jMfsOut.manifolds[mi].infoU;
            let iA = info.x; let iB = info.y; let nPts = min(info.z, 4u);
            let hasB = iB < nB; let dynB = hasB && (u32(b6jBodiesOut.bE[iB].w + 0.5) == 1u);
            let mA = b6jBodiesOut.m[iA]; let invA = b6jBodiesOut.invIner[iA];
            let bA = Bivector(b6jBodiesOut.bE[iA].xyz, b6jBodiesOut.bI[iA].xyz);
            var mB = id_motor(); var invB = vec4<f32>(0.0); var bB = zero_biv();
            if (hasB) { mB = b6jBodiesOut.m[iB]; bB = Bivector(b6jBodiesOut.bE[iB].xyz, b6jBodiesOut.bI[iB].xyz); if (dynB) { invB = b6jBodiesOut.invIner[iB]; } }
            let nW = unit_motor_apply_dir(mB, b6jMfsOut.manifolds[mi].planeB.xyz);
            var dVA = zero_biv(); var dVB = zero_biv();
            for (var k: u32 = 0u; k < nPts; k += 1u) {
                let lamN = b6jMfsOut.manifolds[mi].pts[k].rA.w;
                if (lamN <= 0.0) { continue; }
                let rA = b6jMfsOut.manifolds[mi].pts[k].rA.xyz;
                let vnPre = b6jMfsOut.manifolds[mi].pts[k].aux.x;
                let pAw = unit_motor_apply_point(mA, rA); let lW = make_ray_line(pAw, nW);
                let lA = unit_motor_pullback_line(mA, lW); let lB = unit_motor_pullback_line(mB, lW);
                let wA = effective_inv_mass_inv(invA, lA); let wB = effective_inv_mass_inv(invB, lB);
                let vn = dual_pairing(bA, lA) - dual_pairing(bB, lB);
                let jR = one_sided_restitution_j(lamN, vnPre, vn, restE, gravG, dt, wA, wB);
                dVA = biv_add(dVA, biv_scale( jR, apply_inv_inertia_inv(invA, lA)));
                if (dynB) { dVB = biv_add(dVB, biv_scale(-jR, apply_inv_inertia_inv(invB, lB))); }
                let rBCur = unit_motor_apply_point(motor_rev(mB), pAw);
                let vRel  = point_vel_world(mA, bA, rA) - select(vec3<f32>(0.0), point_vel_world(mB, bB, rBCur), hasB);
                let vT    = vRel - nW * dot(vRel, nW); let vtL2 = dot(vT, vT);
                if (vtL2 > SLIP_EPS * SLIP_EPS) {
                    let vtLen = sqrt(vtL2); let ltW = make_ray_line(pAw, vT / vtLen);
                    let ltA = unit_motor_pullback_line(mA, ltW); let ltB = unit_motor_pullback_line(mB, ltW);
                    let wtSum = effective_inv_mass_inv(invA, ltA) + effective_inv_mass_inv(invB, ltB);
                    let jt = min(muK * (lamN / dt), vtLen / max(wtSum, 1e-8));
                    dVA = biv_add(dVA, biv_scale(-jt, apply_inv_inertia_inv(invA, ltA)));
                    if (dynB) { dVB = biv_add(dVB, biv_scale( jt, apply_inv_inertia_inv(invB, ltB))); }
                }
            }
            b6jMfsOut.jacDeltaAE[mi] = vec4<f32>(dVA.e, 0.0); b6jMfsOut.jacDeltaAI[mi] = vec4<f32>(dVA.i, 0.0);
            b6jMfsOut.jacDeltaBE[mi] = vec4<f32>(dVB.e, 0.0); b6jMfsOut.jacDeltaBI[mi] = vec4<f32>(dVB.i, 0.0);
        }
        storageBarrier();
        for (var b: u32 = lid; b < nB; b += WORKGROUP_SIZE) {
            if (u32(b6jBodiesOut.bE[b].w + 0.5) != 1u) { continue; }
            var sumE = vec3<f32>(0.0); var sumI = vec3<f32>(0.0);
            for (var k: u32 = b6jCSR.incStart[b]; k < b6jCSR.incEnd[b]; k += 1u) {
                let mi = b6jCSR.csrManifolds[k];
                if (b6jMfsOut.manifolds[mi].infoU.x == b) {
                    sumE += b6jMfsOut.jacDeltaAE[mi].xyz; sumI += b6jMfsOut.jacDeltaAI[mi].xyz;
                } else {
                    sumE += b6jMfsOut.jacDeltaBE[mi].xyz; sumI += b6jMfsOut.jacDeltaBI[mi].xyz;
                }
            }
            b6jBodiesOut.bE[b] = vec4<f32>(b6jBodiesOut.bE[b].xyz + omega * sumE, 1.0);
            b6jBodiesOut.bI[b] = vec4<f32>(b6jBodiesOut.bI[b].xyz + omega * sumI, 0.0);
        }
        storageBarrier();
    }
    if (lid == 0u && !diverged) {
        b6jBodiesOut.ikState0.y = b6jBodiesOut.ikState0.y + frameDt;
    }
}

// ==========================================================================
// STAGE C1a & C1b: Zero-Copy Flat TLAS Rebuild + Fused Geometry Setup
//                  (@ENG.ZeroCopyBridge, @ADD.PassFusion(3), 0 B ShMem)
// ==========================================================================
@group(0) @binding(0) var<storage, read> c1aBodies: BodySoA;
@group(0) @binding(1) var<storage, read> c1aMfs: ManifoldBuf;
@group(0) @binding(2) var<storage, read> c1aBuck: ColorBucketsBuf;
@group(0) @binding(3) var<storage, read_write> c1aTlas: SceneTlas;

fn make_tlas_union(a: TlasNode, b: TlasNode, leftIdx: i32, rightIdx: i32) -> TlasNode {
    let aEmpty = a.bMin.x > a.bMax.x;
    let bEmpty = b.bMin.x > b.bMax.x;
    if (aEmpty && bEmpty) { return TlasNode(vec3<f32>(1e30), leftIdx, vec3<f32>(-1e30), rightIdx); }
    if (aEmpty)           { return TlasNode(b.bMin, leftIdx, b.bMax, rightIdx); }
    if (bEmpty)           { return TlasNode(a.bMin, leftIdx, a.bMax, rightIdx); }
    return TlasNode(min(a.bMin, b.bMin), leftIdx, max(a.bMax, b.bMax), rightIdx);
}

@compute @workgroup_size(1, 1, 1)
fn stage_c1a_build_tlas() {
    let numVis = min(u32(c1aBodies.ikState1.w + 0.5), 11u);
    let nMf    = min(c1aMfs.header.x, MAX_MANIFOLDS);

    // Populate 16 leaves of a 31-node complete binary flat TLAS (depth 4 <= 31):
    //   leaves 0..10  -> OBB visual bodies (tower + IK tip + 2 IK arm links)
    //   leaves 11..13 -> 3 physical CGA joint spheres (shoulder, elbow, effTip)
    //   leaves 14..15 -> empty sentinels
    for (var li: u32 = 0u; li < 16u; li += 1u) {
        let nodeIdx = 15u + li;
        if (li < numVis) {
            let m = c1aBodies.m[li];
            let h = c1aBodies.halfExt[li].xyz;
            let c = unit_motor_apply_point(m, vec3<f32>(0.0));
            let e = obb_world_aabb_half(m, h);
            c1aTlas.tlasNodes[nodeIdx] = TlasNode(c - e, i32(li), c + e, -1);
        } else if (li >= 11u && li < 14u) {
            let si = li - 11u;
            let c  = c1aBodies.ikJoints[si].xyz;
            let r  = c1aBodies.ikJoints[si].w;
            let rv = vec3<f32>(r, r, r);
            // Encode CGA sphere occluder as leaf ID 16 + si
            c1aTlas.tlasNodes[nodeIdx] = TlasNode(c - rv, i32(16u + si), c + rv, -1);
        } else {
            c1aTlas.tlasNodes[nodeIdx] = TlasNode(vec3<f32>(1e30), -1, vec3<f32>(-1e30), -1);
        }
    }
    // Bottom-up union of internal nodes 14 down to 0
    for (var ri: i32 = 14; ri >= 0; ri -= 1) {
        let u = u32(ri);
        let l = 2u * u + 1u;
        let r = 2u * u + 2u;
        c1aTlas.tlasNodes[u] = make_tlas_union(c1aTlas.tlasNodes[l], c1aTlas.tlasNodes[r], i32(l), i32(r));
    }

    // Extract per-body dominant manifold color & active seam positions for Mode 2 overlay
    for (var b: u32 = 0u; b < 16u; b += 1u) {
        c1aTlas.bodyColorIdx[b] = UNCOLORED;
    }
    let vizCnt = min(nMf, 32u);
    for (var m: u32 = 0u; m < nMf; m += 1u) {
        let col  = c1aBuck.mfColor[m];
        let info = c1aMfs.manifolds[m].infoU;
        let iA   = info.x; let iB = info.y; let nPts = min(info.z, 4u);
        if (iA < 16u && col < c1aTlas.bodyColorIdx[iA]) { c1aTlas.bodyColorIdx[iA] = col; }
        if (iB < 16u && col < c1aTlas.bodyColorIdx[iB]) { c1aTlas.bodyColorIdx[iB] = col; }
        if (m < vizCnt) {
            var cen = vec3<f32>(0.0);
            for (var k: u32 = 0u; k < nPts; k += 1u) { cen += c1aMfs.manifolds[m].pts[k].wPos.xyz; }
            cen = cen / max(f32(nPts), 1.0);
            c1aTlas.mfVizPosCol[m] = vec4<f32>(cen, f32(col));
        }
    }
    c1aTlas.metaU = vec4<u32>(16u, 31u, vizCnt, 0u);
}

@group(0) @binding(0) var<uniform> c1bParams: FrameParams;
@group(0) @binding(1) var<storage, read> c1bBodies: BodySoA;
@group(0) @binding(2) var<storage, read> c1bSph: array<SphSlot>;
@group(0) @binding(3) var<storage, read_write> c1bTriSlots: array<TriSlot>;
@group(0) @binding(4) var<storage, read_write> c1bSlotCounts: array<u32>;

fn obb_corner_sign(idx: u32) -> vec3<f32> {
    return vec3<f32>(
        select(-1.0, 1.0, (idx & 1u) != 0u),
        select(-1.0, 1.0, (idx & 2u) != 0u),
        select(-1.0, 1.0, (idx & 4u) != 0u)
    );
}

const OBB_TRI_IDX = array<vec3<u32>, 12>(
    vec3<u32>(4u, 7u, 5u), vec3<u32>(4u, 6u, 7u), // +Z
    vec3<u32>(1u, 2u, 0u), vec3<u32>(1u, 3u, 2u), // -Z
    vec3<u32>(5u, 3u, 1u), vec3<u32>(5u, 7u, 3u), // +X
    vec3<u32>(0u, 6u, 4u), vec3<u32>(0u, 2u, 6u), // -X
    vec3<u32>(6u, 3u, 7u), vec3<u32>(6u, 2u, 3u), // +Y
    vec3<u32>(0u, 5u, 1u), vec3<u32>(0u, 4u, 5u)  // -Y
);

fn c1b_write_tri_slot(
    slotIdx: u32,
    q0: vec3<f32>, q1: vec3<f32>, q2: vec3<f32>,
    nWorld: vec3<f32>,
    bodyIdx: u32, srcTriId: u32, subSlot: u32,
    roughness: f32, f0: f32,
    sPx: f32, u0: f32, v0: f32
) {
    let vTet = tetra_vol(q0, q1, q2);
    if (vTet <= 1e-12) { c1bSlotCounts[slotIdx] = 0u; return; }
    let wU = c1bParams.u0.x; let hU = c1bParams.u0.y;
    let wF = f32(wU); let hF = f32(hU); let invS = 0.5 * hF;
    let focal = c1bParams.f0.w;
    let uv0 = proj_image_point(focal, q0);
    let uv1 = proj_image_point(focal, q1);
    let uv2 = proj_image_point(focal, q2);
    let x0 = uv0.x * invS + 0.5 * wF; let y0 = uv0.y * invS + 0.5 * hF;
    let x1 = uv1.x * invS + 0.5 * wF; let y1 = uv1.y * invS + 0.5 * hF;
    let x2 = uv2.x * invS + 0.5 * wF; let y2 = uv2.y * invS + 0.5 * hF;
    let pxMin = i32(floor(min(x0, min(x1, x2))));
    let pxMax = i32(floor(max(x0, max(x1, x2))));
    let pyMin = i32(floor(min(y0, min(y1, y2))));
    let pyMax = i32(floor(max(y0, max(y1, y2))));
    let wI = i32(wU); let hI = i32(hU);
    if (pxMax < 0 || pyMax < 0 || pxMin >= wI || pyMin >= hI) { c1bSlotCounts[slotIdx] = 0u; return; }
    let tXM = i32(c1bParams.u0.z) - 1; let tYM = i32(c1bParams.u0.w) - 1;
    let tx0 = u32(clamp(pxMin >> 4, 0, tXM));
    let ty0 = u32(clamp(pyMin >> 4, 0, tYM));
    let tx1 = u32(clamp(min(wI - 1, pxMax) >> 4, 0, tXM));
    let ty1 = u32(clamp(min(hI - 1, pyMax) >> 4, 0, tYM));
    if (tx1 < tx0 || ty1 < ty0) { c1bSlotCounts[slotIdx] = 0u; return; }
    let e12 = edge_coeffs_to_pixel(edge_coeffs_img(focal, edge_plane_ordered(q1, q2)), sPx, u0, v0);
    let e20 = edge_coeffs_to_pixel(edge_coeffs_img(focal, edge_plane_ordered(q2, q0)), sPx, u0, v0);
    let e01 = edge_coeffs_to_pixel(edge_coeffs_img(focal, edge_plane_ordered(q0, q1)), sPx, u0, v0);
    let slotMeta = ((bodyIdx & 0xFFu) << 16u) | ((srcTriId & 0x7FFFu) << 1u) | (subSlot & 1u);
    let rect = pack_rect(tx0, ty0, tx1, ty1);
    c1bTriSlots[slotIdx] = TriSlot(
        vec4<f32>(e12, 1.0 / vTet),
        vec4<f32>(e20, bitcast<f32>(slotMeta)),
        vec4<f32>(e01, roughness),
        vec4<f32>(q0, f0),
        vec4<f32>(q1, 0.0),
        vec4<f32>(q2, 0.0),
        vec4<f32>(nWorld, bitcast<f32>(rect))
    );
    c1bSlotCounts[slotIdx] = (tx1 - tx0 + 1u) * (ty1 - ty0 + 1u);
}

@compute @workgroup_size(64, 1, 1)
fn stage_c1b_geom_setup(@builtin(global_invocation_id) gid: vec3<u32>) {
    let idx        = gid.x;
    let numTris    = c1bParams.u3.x;
    let numSph     = c1bParams.u3.y;
    let numTriSlot = c1bParams.u2.w;
    if (idx >= numTris + numSph) { return; }

    let camRev = c1bBodies.camRev;
    let wF = f32(c1bParams.u0.x); let hF = f32(c1bParams.u0.y);
    let sPx = 2.0 / hF; let u0 = -0.5 * wF * sPx; let v0 = -0.5 * hF * sPx;

    if (idx < numTris) {
        var pw0: vec3<f32>; var pw1: vec3<f32>; var pw2: vec3<f32>;
        var nWorld: vec3<f32>;
        var bodyIdx: u32 = 255u;
        var rough: f32 = 0.56;
        var f0: f32 = 0.04;
        if (idx < 128u) {
            // 8x8 subdivided watertight studio floor (128 triangles, x/z in [-4.8, 4.8])
            let quadId = idx >> 1u;
            let gx = quadId & 7u; let gz = quadId >> 3u;
            let x0 = -4.8 + f32(gx) * 1.2; let x1 = -4.8 + f32(gx + 1u) * 1.2;
            let z0 = -4.8 + f32(gz) * 1.2; let z1 = -4.8 + f32(gz + 1u) * 1.2;
            let p00 = vec3<f32>(x0, 0.0, z0); let p10 = vec3<f32>(x1, 0.0, z0);
            let p11 = vec3<f32>(x1, 0.0, z1); let p01 = vec3<f32>(x0, 0.0, z1);
            if ((idx & 1u) == 0u) { pw0 = p00; pw1 = p10; pw2 = p11; }
            else                  { pw0 = p00; pw1 = p11; pw2 = p01; }
            nWorld = vec3<f32>(0.0, 1.0, 0.0);
        } else {
            let localT = idx - 128u;
            bodyIdx = localT / 12u;
            let fTri = localT % 12u;
            let m = c1bBodies.m[bodyIdx];
            let h = c1bBodies.halfExt[bodyIdx].xyz;
            let ti = OBB_TRI_IDX[fTri];
            pw0 = unit_motor_apply_point(m, obb_corner_sign(ti.x) * h);
            pw1 = unit_motor_apply_point(m, obb_corner_sign(ti.y) * h);
            pw2 = unit_motor_apply_point(m, obb_corner_sign(ti.z) * h);
            nWorld = safe_norm3(cross(pw2 - pw0, pw1 - pw0), vec3<f32>(0.0, 1.0, 0.0));
            rough = c1bBodies.albedoRg[bodyIdx].w;
            f0    = c1bBodies.matExtra[bodyIdx].x;
        }
        let c0 = unit_motor_apply_point(camRev, pw0);
        let c1 = unit_motor_apply_point(camRev, pw1);
        let c2 = unit_motor_apply_point(camRev, pw2);
        let zNear  = c1bParams.f0.z;
        let piNear = vec4<f32>(0.0, 0.0, 1.0, -zNear);
        let pts = array<vec3<f32>, 3>(c0, c1, c2);
        let ins = array<bool, 3>(plane_join_point(piNear, c0) >= 0.0, plane_join_point(piNear, c1) >= 0.0, plane_join_point(piNear, c2) >= 0.0);
        var poly: array<vec3<f32>, 4>; var nV: u32 = 0u;
        for (var e: u32 = 0u; e < 3u; e += 1u) {
            let ne = (e + 1u) % 3u;
            if (ins[e] && ins[ne])       { poly[nV] = pts[ne]; nV += 1u; }
            else if (ins[e] && !ins[ne]) { poly[nV] = clip_edge_near(zNear, pts[e], pts[ne]); nV += 1u; }
            else if (!ins[e] && ins[ne]) { poly[nV] = clip_edge_near(zNear, pts[e], pts[ne]); nV += 1u; poly[nV] = pts[ne]; nV += 1u; }
        }
        let slot0 = 2u * idx; let slot1 = slot0 + 1u;
        if (nV >= 3u) { c1b_write_tri_slot(slot0, poly[0], poly[1], poly[2], nWorld, bodyIdx, idx, 0u, rough, f0, sPx, u0, v0); }
        else          { c1bSlotCounts[slot0] = 0u; }
        if (nV == 4u) { c1b_write_tri_slot(slot1, poly[0], poly[2], poly[3], nWorld, bodyIdx, idx, 1u, rough, f0, sPx, u0, v0); }
        else          { c1bSlotCounts[slot1] = 0u; }
    } else {
        // Local CGA Analytic Sphere slot count from Stage A1 SphSlots
        let sphIdx  = idx - numTris;
        let slotIdx = numTriSlot + sphIdx;
        let sp      = c1bSph[sphIdx];
        let act     = bitcast<u32>(sp.extra.w);
        if (act == 0u) {
            c1bSlotCounts[slotIdx] = 0u;
        } else {
            let rect = bitcast<u32>(sp.extra.z);
            let tx0 = rect & 0xFFu; let ty0 = (rect >> 8u) & 0xFFu;
            let tx1 = (rect >> 16u) & 0xFFu; let ty1 = (rect >> 24u) & 0xFFu;
            c1bSlotCounts[slotIdx] = (tx1 - tx0 + 1u) * (ty1 - ty0 + 1u);
        }
    }
}

// ==========================================================================
// STAGE C2: 2-Workgroup Hierarchical Blelloch Exclusive Scan (B = 512, 2,048 B)
//           Supports up to 1,024 slots (covers full 884-slot MVP budget!)
// ==========================================================================
@group(0) @binding(0) var<uniform> c2aParams: FrameParams;
@group(0) @binding(1) var<storage, read> c2aCounts: array<u32>;
@group(0) @binding(2) var<storage, read_write> c2aLocalScan: array<u32>;
@group(0) @binding(3) var<storage, read_write> c2aBlockSums: array<u32>;

var<workgroup> wgC2Scan: array<u32, 512>; // 2,048 B

@compute @workgroup_size(256, 1, 1)
fn stage_c2a_scan_blocks(
    @builtin(workgroup_id) wgIdV: vec3<u32>,
    @builtin(local_invocation_id) lidV: vec3<u32>
) {
    let wg  = wgIdV.x; let lid = lidV.x;
    let tot = c2aParams.u3.z;
    let i0  = wg * 512u + 2u * lid; let i1 = i0 + 1u;
    wgC2Scan[2u * lid]      = select(0u, c2aCounts[i0], i0 < tot);
    wgC2Scan[2u * lid + 1u] = select(0u, c2aCounts[i1], i1 < tot);
    var offset: u32 = 1u;
    for (var d: u32 = 256u; d > 0u; d = d >> 1u) {
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u; let bi = offset * (2u * lid + 2u) - 1u;
            wgC2Scan[bi] = wgC2Scan[bi] + wgC2Scan[ai];
        }
        offset = offset << 1u;
    }
    workgroupBarrier();
    if (lid == 0u) { c2aBlockSums[wg] = wgC2Scan[511u]; wgC2Scan[511u] = 0u; }
    for (var d: u32 = 1u; d < 512u; d = d << 1u) {
        offset = offset >> 1u;
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u; let bi = offset * (2u * lid + 2u) - 1u;
            let tmp = wgC2Scan[ai]; wgC2Scan[ai] = wgC2Scan[bi]; wgC2Scan[bi] = wgC2Scan[bi] + tmp;
        }
    }
    workgroupBarrier();
    if (i0 < tot) { c2aLocalScan[i0] = wgC2Scan[2u * lid]; }
    if (i1 < tot) { c2aLocalScan[i1] = wgC2Scan[2u * lid + 1u]; }
}

@group(0) @binding(0) var<uniform> c2bParams: FrameParams;
@group(0) @binding(1) var<storage, read> c2bCounts: array<u32>;
@group(0) @binding(2) var<storage, read> c2bBlockSums: array<u32>;
@group(0) @binding(3) var<storage, read_write> c2bBlockOffs: array<u32>;
@group(0) @binding(4) var<storage, read_write> c2bOffsets: array<u32>;
@group(0) @binding(5) var<storage, read_write> c2bMeta: PipeMeta;
@group(0) @binding(6) var<storage, read_write> c2bIndirect: IndirectArgs;

@compute @workgroup_size(1, 1, 1)
fn stage_c2b_scan_sums() {
    let totSlots   = c2bParams.u3.z;
    let numTris    = c2bParams.u3.x;
    let numSph     = c2bParams.u3.y;
    let numTriSlot = c2bParams.u2.w;
    let maxPairs   = c2bParams.u2.z;
    let nBlocks    = (totSlots + 511u) / 512u;
    var run: u32   = 0u;
    for (var b: u32 = 0u; b < nBlocks; b += 1u) {
        c2bBlockOffs[b] = run;
        run += c2bBlockSums[b];
    }
    let rawTot  = run;
    let clamped = min(rawTot, maxPairs);
    let rGroups = select(0u, (clamped + 255u) / 256u, clamped > 0u);
    let hLen    = 16u * rGroups;
    let hBlocks = select(0u, (hLen + 511u) / 512u, hLen > 0u);
    var actTri: u32 = 0u; var actSph: u32 = 0u; var spl2: u32 = 0u;
    for (var ti: u32 = 0u; ti < numTris; ti += 1u) {
        let a = c2bCounts[2u * ti] > 0u; let b = c2bCounts[2u * ti + 1u] > 0u;
        if (a) { actTri += 1u; } if (b) { actTri += 1u; } if (a && b) { spl2 += 1u; }
    }
    for (var si: u32 = 0u; si < numSph; si += 1u) {
        if (c2bCounts[numTriSlot + si] > 0u) { actSph += 1u; }
    }
    c2bOffsets[totSlots]     = rawTot;
    c2bMeta.rawTotalPairs    = rawTot;
    c2bMeta.clampedPairs     = clamped;
    c2bMeta.overflowFlag     = select(0u, 1u, rawTot > maxPairs);
    c2bMeta.radixGroups      = rGroups;
    c2bMeta.histLen          = hLen;
    c2bMeta.histScanBlocks   = hBlocks;
    c2bMeta.activeTriSlots   = actTri;
    c2bMeta.activeSphSlots   = actSph;
    c2bMeta.split2Count      = spl2;
    c2bIndirect.expandX      = rGroups; c2bIndirect.expandY   = 1u; c2bIndirect.expandZ   = 1u;
    c2bIndirect.radixX       = rGroups; c2bIndirect.radixY    = 1u; c2bIndirect.radixZ    = 1u;
    c2bIndirect.histScanX    = hBlocks; c2bIndirect.histScanY = 1u; c2bIndirect.histScanZ = 1u;
    c2bIndirect.rangeX       = rGroups; c2bIndirect.rangeY    = 1u; c2bIndirect.rangeZ    = 1u;
}

@group(0) @binding(0) var<uniform> c2cParams: FrameParams;
@group(0) @binding(1) var<storage, read> c2cLocalScan: array<u32>;
@group(0) @binding(2) var<storage, read> c2cBlockOffs: array<u32>;
@group(0) @binding(3) var<storage, read_write> c2cOffsets: array<u32>;

@compute @workgroup_size(256, 1, 1)
fn stage_c2c_add_offsets(
    @builtin(workgroup_id) wgIdV: vec3<u32>,
    @builtin(local_invocation_id) lidV: vec3<u32>
) {
    let wg  = wgIdV.x; let lid = lidV.x; let tot = c2cParams.u3.z;
    let boff = c2cBlockOffs[wg];
    let i0 = wg * 512u + 2u * lid; let i1 = i0 + 1u;
    if (i0 < tot) { c2cOffsets[i0] = c2cLocalScan[i0] + boff; }
    if (i1 < tot) { c2cOffsets[i1] = c2cLocalScan[i1] + boff; }
}

// ==========================================================================
// STAGE C3: Load-Balanced O(log M) Binary-Search Parallel Expand (@GPU.ParExpand)
// ==========================================================================
@group(0) @binding(0) var<uniform> c3Params: FrameParams;
@group(0) @binding(1) var<storage, read> c3Offsets: array<u32>;
@group(0) @binding(2) var<storage, read> c3TriSlots: array<TriSlot>;
@group(0) @binding(3) var<storage, read> c3SphSlots: array<SphSlot>;
@group(0) @binding(4) var<storage, read> c3Meta: PipeMeta;
@group(0) @binding(5) var<storage, read_write> c3KeysA: array<u32>;

@compute @workgroup_size(256, 1, 1)
fn stage_c3_par_expand(@builtin(global_invocation_id) gidV: vec3<u32>) {
    let p = gidV.x;
    if (p >= c3Meta.clampedPairs || p >= c3Params.u2.z) { return; }
    let totSlots   = c3Params.u3.z;
    let numTriSlot = c3Params.u2.w;
    var lo: u32 = 0u; var hi: u32 = totSlots;
    let maxIt: u32 = 32u - countLeadingZeros(totSlots);
    for (var it: u32 = 0u; it < maxIt; it += 1u) {
        let mid = (lo + hi) >> 1u;
        if (c3Offsets[mid] <= p) { lo = mid + 1u; } else { hi = mid; }
    }
    let slotId = lo - 1u;
    let r = p - c3Offsets[slotId];
    var packedRect: u32;
    if (slotId < numTriSlot) { packedRect = bitcast<u32>(c3TriSlots[slotId].nrmRect.w); }
    else                     { packedRect = bitcast<u32>(c3SphSlots[slotId - numTriSlot].extra.z); }
    let tx0 = packedRect & 0xFFu; let ty0 = (packedRect >> 8u) & 0xFFu;
    let tx1 = (packedRect >> 16u) & 0xFFu;
    let wS = tx1 - tx0 + 1u;
    let tx = tx0 + (r % wS); let ty = ty0 + (r / wS);
    let tileId = ty * c3Params.u0.z + tx;
    c3KeysA[p] = (tileId << 16u) | (slotId & 0xFFFFu);
}

// ==========================================================================
// STAGE C4: Zero-Atomic 4-bit x 4-Pass Transposed Parallel Stable Radix Sort
//           Ping-Pong Pairs_A <-> Pairs_B (even 4 passes -> lands in Pairs_A!)
// ==========================================================================
@group(0) @binding(0) var<uniform> c4aPass: RadixPassUniform;
@group(0) @binding(1) var<storage, read> c4aKeysIn: array<u32>;
@group(0) @binding(2) var<storage, read> c4aMeta: PipeMeta;
@group(0) @binding(3) var<storage, read_write> c4aBlockCounts: array<u32>;
@group(0) @binding(4) var<storage, read_write> c4aLocalRanks: array<u32>;

var<workgroup> wgC4aScan: array<u32, 256>; // 1,024 B

@compute @workgroup_size(256, 1, 1)
fn stage_c4a_radix_hist(
    @builtin(workgroup_id) wgIdV: vec3<u32>,
    @builtin(local_invocation_id) lidV: vec3<u32>
) {
    let g = wgIdV.x; let lid = lidV.x; let gid = g * 256u + lid;
    let pLen = c4aMeta.clampedPairs; let gCnt = c4aMeta.radixGroups;
    let inR  = gid < pLen;
    var myDig: u32 = 99u;
    if (inR) { myDig = (c4aKeysIn[gid] >> c4aPass.bitShift) & 0xFu; }
    for (var d: u32 = 0u; d < 16u; d += 1u) {
        wgC4aScan[lid] = select(0u, 1u, inR && myDig == d);
        var offset: u32 = 1u;
        for (var s: u32 = 128u; s > 0u; s = s >> 1u) {
            workgroupBarrier();
            if (lid < s) {
                let ai = offset * (2u * lid + 1u) - 1u; let bi = offset * (2u * lid + 2u) - 1u;
                wgC4aScan[bi] = wgC4aScan[bi] + wgC4aScan[ai];
            }
            offset = offset << 1u;
        }
        workgroupBarrier();
        if (lid == 0u && g < gCnt) { c4aBlockCounts[d * gCnt + g] = wgC4aScan[255u]; wgC4aScan[255u] = 0u; }
        for (var s: u32 = 1u; s < 256u; s = s << 1u) {
            offset = offset >> 1u;
            workgroupBarrier();
            if (lid < s) {
                let ai = offset * (2u * lid + 1u) - 1u; let bi = offset * (2u * lid + 2u) - 1u;
                let tmp = wgC4aScan[ai]; wgC4aScan[ai] = wgC4aScan[bi]; wgC4aScan[bi] = wgC4aScan[bi] + tmp;
            }
        }
        workgroupBarrier();
        if (inR && myDig == d) { c4aLocalRanks[gid] = wgC4aScan[lid]; }
        workgroupBarrier();
    }
}

@group(0) @binding(0) var<storage, read> c4bIn: array<u32>;
@group(0) @binding(1) var<storage, read> c4bMeta: PipeMeta;
@group(0) @binding(2) var<storage, read_write> c4bLocalScan: array<u32>;
@group(0) @binding(3) var<storage, read_write> c4bBlockSums: array<u32>;

var<workgroup> wgC4bScan: array<u32, 512>; // 2,048 B

@compute @workgroup_size(256, 1, 1)
fn stage_c4b_scan_blocks(
    @builtin(workgroup_id) wgIdV: vec3<u32>,
    @builtin(local_invocation_id) lidV: vec3<u32>
) {
    let wg = wgIdV.x; let lid = lidV.x; let len = c4bMeta.histLen;
    let i0 = wg * 512u + 2u * lid; let i1 = i0 + 1u;
    wgC4bScan[2u * lid]      = select(0u, c4bIn[i0], i0 < len);
    wgC4bScan[2u * lid + 1u] = select(0u, c4bIn[i1], i1 < len);
    var offset: u32 = 1u;
    for (var d: u32 = 256u; d > 0u; d = d >> 1u) {
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u; let bi = offset * (2u * lid + 2u) - 1u;
            wgC4bScan[bi] = wgC4bScan[bi] + wgC4bScan[ai];
        }
        offset = offset << 1u;
    }
    workgroupBarrier();
    if (lid == 0u) { c4bBlockSums[wg] = wgC4bScan[511u]; wgC4bScan[511u] = 0u; }
    for (var d: u32 = 1u; d < 512u; d = d << 1u) {
        offset = offset >> 1u;
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u; let bi = offset * (2u * lid + 2u) - 1u;
            let tmp = wgC4bScan[ai]; wgC4bScan[ai] = wgC4bScan[bi]; wgC4bScan[bi] = wgC4bScan[bi] + tmp;
        }
    }
    workgroupBarrier();
    if (i0 < len) { c4bLocalScan[i0] = wgC4bScan[2u * lid]; }
    if (i1 < len) { c4bLocalScan[i1] = wgC4bScan[2u * lid + 1u]; }
}

@group(0) @binding(0) var<storage, read> c4cSums: array<u32>;
@group(0) @binding(1) var<storage, read> c4cMeta: PipeMeta;
@group(0) @binding(2) var<storage, read_write> c4cOffs: array<u32>;

var<workgroup> wgC4cScan: array<u32, 512>; // 2,048 B

@compute @workgroup_size(256, 1, 1)
fn stage_c4c_scan_sums(@builtin(local_invocation_id) lidV: vec3<u32>) {
    let lid = lidV.x; let len = c4cMeta.histScanBlocks;
    let i0 = 2u * lid; let i1 = i0 + 1u;
    wgC4cScan[i0] = select(0u, c4cSums[i0], i0 < len);
    wgC4cScan[i1] = select(0u, c4cSums[i1], i1 < len);
    var offset: u32 = 1u;
    for (var d: u32 = 256u; d > 0u; d = d >> 1u) {
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u; let bi = offset * (2u * lid + 2u) - 1u;
            wgC4cScan[bi] = wgC4cScan[bi] + wgC4cScan[ai];
        }
        offset = offset << 1u;
    }
    workgroupBarrier();
    if (lid == 0u) { wgC4cScan[511u] = 0u; }
    for (var d: u32 = 1u; d < 512u; d = d << 1u) {
        offset = offset >> 1u;
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u; let bi = offset * (2u * lid + 2u) - 1u;
            let tmp = wgC4cScan[ai]; wgC4cScan[ai] = wgC4cScan[bi]; wgC4cScan[bi] = wgC4cScan[bi] + tmp;
        }
    }
    workgroupBarrier();
    if (i0 < len) { c4cOffs[i0] = wgC4cScan[i0]; }
    if (i1 < len) { c4cOffs[i1] = wgC4cScan[i1]; }
}

@group(0) @binding(0) var<storage, read> c4dLocalScan: array<u32>;
@group(0) @binding(1) var<storage, read> c4dBlockOffs: array<u32>;
@group(0) @binding(2) var<storage, read> c4dMeta: PipeMeta;
@group(0) @binding(3) var<storage, read_write> c4dOutOffsets: array<u32>;

@compute @workgroup_size(256, 1, 1)
fn stage_c4d_add_offsets(
    @builtin(workgroup_id) wgIdV: vec3<u32>,
    @builtin(local_invocation_id) lidV: vec3<u32>
) {
    let wg = wgIdV.x; let lid = lidV.x; let len = c4dMeta.histLen;
    let boff = c4dBlockOffs[wg];
    let i0 = wg * 512u + 2u * lid; let i1 = i0 + 1u;
    if (i0 < len) { c4dOutOffsets[i0] = c4dLocalScan[i0] + boff; }
    if (i1 < len) { c4dOutOffsets[i1] = c4dLocalScan[i1] + boff; }
}

@group(0) @binding(0) var<uniform> c4ePass: RadixPassUniform;
@group(0) @binding(1) var<storage, read> c4eKeysIn: array<u32>;
@group(0) @binding(2) var<storage, read> c4eBlockOffs: array<u32>;
@group(0) @binding(3) var<storage, read> c4eLocalRanks: array<u32>;
@group(0) @binding(4) var<storage, read> c4eMeta: PipeMeta;
@group(0) @binding(5) var<storage, read_write> c4eKeysOut: array<u32>;

@compute @workgroup_size(256, 1, 1)
fn stage_c4e_radix_scatter(
    @builtin(workgroup_id) wgIdV: vec3<u32>,
    @builtin(local_invocation_id) lidV: vec3<u32>
) {
    let g = wgIdV.x; let gid = g * 256u + lidV.x;
    if (gid >= c4eMeta.clampedPairs) { return; }
    let k   = c4eKeysIn[gid];
    let d   = (k >> c4ePass.bitShift) & 0xFu;
    let dst = c4eBlockOffs[d * c4eMeta.radixGroups + g] + c4eLocalRanks[gid];
    c4eKeysOut[dst] = k;
}

// ==========================================================================
// STAGE C5: Tile Boundary Extraction (@RST.TileBinning, 0 B ShMem)
// ==========================================================================
@group(0) @binding(0) var<uniform> c5aParams: FrameParams;
@group(0) @binding(1) var<storage, read_write> c5aRanges: array<TileRange>;

@compute @workgroup_size(256, 1, 1)
fn stage_c5a_clear_ranges(@builtin(global_invocation_id) gidV: vec3<u32>) {
    let t = gidV.x;
    if (t < c5aParams.u0.z * c5aParams.u0.w) { c5aRanges[t] = TileRange(0u, 0u); }
}

@group(0) @binding(0) var<storage, read> c5bSortedKeys: array<u32>;
@group(0) @binding(1) var<storage, read> c5bMeta: PipeMeta;
@group(0) @binding(2) var<storage, read_write> c5bRanges: array<TileRange>;

@compute @workgroup_size(256, 1, 1)
fn stage_c5b_tile_ranges(@builtin(global_invocation_id) gidV: vec3<u32>) {
    let p = gidV.x; let n = c5bMeta.clampedPairs;
    if (p >= n) { return; }
    let t = c5bSortedKeys[p] >> 16u;
    if (p == 0u || (c5bSortedKeys[p - 1u] >> 16u) != t) { c5bRanges[t].start = p; }
    if (p + 1u == n || (c5bSortedKeys[p + 1u] >> 16u) != t) { c5bRanges[t].end = p + 1u; }
}

// ==========================================================================
// STAGE C6: 16x16 Zero-Copy Hybrid Tile Rasterizer & GGX + 2-Level Shadow
//           (@ENG.HybridRender, @RST.TileKernelDef)
// Workgroup memory: 32*112 + 32*4 + 8 == STRICTLY 3,720 B (22.7% of 16 KB)
// Storage buffers: 6 read + 1 read_write == 7 <= 8 WebGPU default limit!
// ==========================================================================
@group(0) @binding(0) var<uniform> c6Params: FrameParams;
@group(0) @binding(1) var<storage, read> c6Bodies: BodySoA;
@group(0) @binding(2) var<storage, read> c6Tlas: SceneTlas;
@group(0) @binding(3) var<storage, read> c6TriSlots: array<TriSlot>;
@group(0) @binding(4) var<storage, read> c6SphSlots: array<SphSlot>;
@group(0) @binding(5) var<storage, read> c6SortedKeys: array<u32>;
@group(0) @binding(6) var<storage, read> c6TileRanges: array<TileRange>;
@group(0) @binding(7) var<storage, read_write> c6OutPixels: array<u32>;

var<workgroup> wgRangeStart: u32;              // 4 B
var<workgroup> wgRangeEnd:   u32;              // 4 B
var<workgroup> wgSlotIds:    array<u32, 32>;   // 128 B
var<workgroup> wgTris:       array<TriSlot, 32>; // 3,584 B (Total == 3,720 B!)

fn shadow_any_hit_tlas(pHitW: vec3<f32>, nW: vec3<f32>) -> bool {
    if ((c6Params.u1.w & 2u) == 0u) { return false; }
    let pBias = pHitW + c6Params.f2.w * nW;
    let dir   = c6Bodies.lightPos.xyz - pBias;
    let rayW  = make_ray_pair(pBias, dir);
    let tMin  = 0.001; let tMax = 0.999;
    var stack: array<u32, 32>;
    stack[0] = 0u;
    var sp: u32 = 1u;
    while (sp > 0u) {
        sp -= 1u;
        let u    = stack[sp];
        let node = c6Tlas.tlasNodes[u];
        if (node.bMin.x > node.bMax.x) { continue; }
        if (ray_slab_intersect(rayW, node.bMin, node.bMax, tMin, tMax).x < 0.5) { continue; }
        if (node.rightOrLeaf < 0) {
            let lid = node.leftOrBody;
            if (lid < 0) { continue; }
            if (lid < 16) {
                let bi = u32(lid);
                let locRay = unit_motor_pullback_ray(c6Bodies.m[bi], rayW);
                let h = c6Bodies.halfExt[bi].xyz;
                if (ray_slab_intersect(locRay, -h, h, tMin, tMax).x > 0.5) { return true; }
            } else {
                let si = u32(lid - 16);
                let j  = c6Bodies.ikJoints[si];
                let locRay = unit_motor_pullback_ray(make_translator(j.xyz), rayW);
                if (cga_sphere_shadow_hit(locRay, j.w, tMin, tMax)) { return true; }
            }
        } else {
            stack[sp] = u32(node.rightOrLeaf); sp += 1u;
            stack[sp] = u32(node.leftOrBody);  sp += 1u;
        }
    }
    return false;
}

fn floor_albedo(pW: vec3<f32>) -> vec3<f32> {
    let gx = floor(pW.x / 1.2 + 4.0); let gz = floor(pW.z / 1.2 + 4.0);
    let chk = ((i32(gx) + i32(gz)) & 1) != 0;
    let fx = abs(fract(pW.x / 1.2 + 4.0) - 0.5); let fz = abs(fract(pW.z / 1.2 + 4.0) - 0.5);
    let gridLine = max(fx, fz) > 0.48;
    let baseC = select(vec3<f32>(0.88, 0.84, 0.76), vec3<f32>(0.70, 0.66, 0.58), chk);
    return select(baseC, vec3<f32>(0.42, 0.39, 0.35), gridLine);
}

fn heatmap_ramp(t0: f32) -> vec3<f32> {
    let t = clamp(t0, 0.0, 1.0);
    let c0 = vec3<f32>(0.94, 0.93, 0.89);
    let c1 = vec3<f32>(0.24, 0.65, 0.62);
    let c2 = vec3<f32>(0.90, 0.68, 0.22);
    let c3 = vec3<f32>(0.80, 0.22, 0.20);
    if (t < 0.33) { return mix(c0, c1, t / 0.33); }
    if (t < 0.66) { return mix(c1, c2, (t - 0.33) / 0.33); }
    return mix(c2, c3, (t - 0.66) / 0.34);
}

fn shade_hit_linear(slotId: u32, pCam: vec3<f32>, nHintW: vec3<f32>, isSph: bool, colorOverlay: bool) -> vec3<f32> {
    let pW = unit_motor_apply_point(c6Bodies.camMotor, pCam);
    let numTriSlot = c6Params.u2.w;
    var nW: vec3<f32>; var alb: vec3<f32>; var rough: f32; var f0: f32;
    if (isSph) {
        let sp = c6SphSlots[slotId - numTriSlot];
        nW = safe_norm3(unit_motor_apply_dir(c6Bodies.camMotor, safe_norm3(pCam - sp.cenRad.xyz, vec3<f32>(0.0, 1.0, 0.0))), vec3<f32>(0.0, 1.0, 0.0));
        alb = sp.albedoR.xyz; rough = sp.albedoR.w; f0 = sp.extra.x;
    } else {
        let ts = c6TriSlots[slotId];
        let slotMeta = bitcast<u32>(ts.e1.w);
        let bodyIdx  = (slotMeta >> 16u) & 0xFFu;
        nW    = safe_norm3(nHintW, vec3<f32>(0.0, 1.0, 0.0));
        rough = ts.e2.w; f0 = ts.p0.w;
        if (bodyIdx == 255u) {
            alb = floor_albedo(pW);
        } else {
            alb = c6Bodies.albedoRg[bodyIdx].xyz;
            if (colorOverlay) {
                let role = u32(c6Bodies.bE[bodyIdx].w + 0.5);
                if (role == 1u) {
                    let cIdx = c6Tlas.bodyColorIdx[bodyIdx];
                    if (cIdx != UNCOLORED) { alb = mix(alb, graph_color_rgb(cIdx), 0.72); }
                    else                   { alb = vec3<f32>(0.76, 0.75, 0.72); }
                } else if (role == 2u) {
                    alb = vec3<f32>(0.18, 0.34, 0.80); // B_stat kinematic tip
                }
            }
        }
    }
    // Highlight live colored contact-manifold seams in Mode 2
    if (colorOverlay && !isSph) {
        let nViz = c6Tlas.metaU.z;
        for (var vm: u32 = 0u; vm < nViz; vm += 1u) {
            let v = c6Tlas.mfVizPosCol[vm];
            let d = pW - v.xyz;
            let d2 = dot(d, d);
            if (d2 < 0.028) {
                let gc = graph_color_rgb(u32(v.w + 0.5));
                alb = mix(alb, gc * 1.45, smoothstep(0.028, 0.004, d2));
            }
        }
    }
    let occ   = shadow_any_hit_tlas(pW, nW);
    let vis   = select(1.0, 0.0, occ);
    let wo    = safe_norm3(c6Bodies.camPosFocal.xyz - pW, vec3<f32>(0.0, 0.0, 1.0));
    let toL   = c6Bodies.lightPos.xyz - pW;
    let dist2 = max(dot(toL, toL), 0.001);
    let wi    = toL / sqrt(dist2);
    let ndl   = max(0.0, dot(nW, wi));
    let ndv   = max(0.0, dot(nW, wo));
    let amb   = (0.42 + 0.30 * (0.5 + 0.5 * nW.y)) * alb;
    let fSpec = select(0.0, brdf_ggx_cook_torrance(rough, f0, nW, wi, wo), ndv > 0.0);
    let fDiff = (1.0 - f0) * (1.0 / 3.14159265);
    let att   = (vis * ndl) / (1.0 + 0.018 * dist2);
    return amb + (fDiff * alb + vec3<f32>(fSpec)) * c6Bodies.lightCol.xyz * att;
}

fn pack_rgba8(rgb: vec3<f32>) -> u32 {
    let c = clamp(rgb, vec3<f32>(0.0), vec3<f32>(1.0));
    return u32(c.x * 255.0 + 0.5) | (u32(c.y * 255.0 + 0.5) << 8u) | (u32(c.z * 255.0 + 0.5) << 16u) | (0xFFu << 24u);
}

@compute @workgroup_size(16, 16, 1)
fn stage_c6_tile_raster_shade(
    @builtin(workgroup_id) wgId: vec3<u32>,
    @builtin(local_invocation_id) lid: vec3<u32>,
    @builtin(local_invocation_index) lidx: u32
) {
    let tileId = wgId.y * c6Params.u0.z + wgId.x;
    if (lidx == 0u) {
        let rng = c6TileRanges[tileId];
        wgRangeStart = rng.start; wgRangeEnd = rng.end;
    }
    let rStart = workgroupUniformLoad(&wgRangeStart);
    let rEnd   = workgroupUniformLoad(&wgRangeEnd);

    let px = wgId.x * 16u + lid.x; let py = wgId.y * 16u + lid.y;
    let xc = f32(px) + 0.5; let yc = f32(py) + 0.5;
    let wF = f32(c6Params.u0.x); let hF = f32(c6Params.u0.y);
    let sPx = 2.0 / hF; let u0 = -0.5 * wF * sPx; let v0 = -0.5 * hF * sPx;
    let focal = c6Params.f0.w; let zNear = c6Params.f0.z;
    let subDirs = array<vec3<f32>, 4>(
        vec3<f32>((xc - 0.25) * sPx + u0, (yc - 0.25) * sPx + v0, focal),
        vec3<f32>((xc + 0.25) * sPx + u0, (yc - 0.25) * sPx + v0, focal),
        vec3<f32>((xc - 0.25) * sPx + u0, (yc + 0.25) * sPx + v0, focal),
        vec3<f32>((xc + 0.25) * sPx + u0, (yc + 0.25) * sPx + v0, focal)
    );

    var zInv   = array<f32, 4>(0.0, 0.0, 0.0, 0.0);
    var primId = array<u32, 4>(0xFFFFFFFFu, 0xFFFFFFFFu, 0xFFFFFFFFu, 0xFFFFFFFFu);
    var hitPos = array<vec3<f32>, 4>(vec3<f32>(0.0), vec3<f32>(0.0), vec3<f32>(0.0), vec3<f32>(0.0));
    var hitNrm = array<vec3<f32>, 4>(vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(0.0, 1.0, 0.0));

    let numTriSlot = c6Params.u2.w;
    for (var base: u32 = rStart; base < rEnd; base += 32u) {
        let count = min(32u, rEnd - base);
        if (lidx < count) {
            let slot = c6SortedKeys[base + lidx] & 0xFFFFu;
            wgSlotIds[lidx] = slot;
            if (slot < numTriSlot) { wgTris[lidx] = c6TriSlots[slot]; }
        }
        workgroupBarrier();
        for (var k: u32 = 0u; k < count; k += 1u) {
            let slot = wgSlotIds[k];
            if (slot < numTriSlot) {
                let ts = wgTris[k];
                let e12v = eval_edge_pinned_2x2(ts.e0.xyz, xc, yc);
                let e20v = eval_edge_pinned_2x2(ts.e1.xyz, xc, yc);
                let e01v = eval_edge_pinned_2x2(ts.e2.xyz, xc, yc);
                let e12a = array<f32, 4>(e12v.x, e12v.y, e12v.z, e12v.w);
                let e20a = array<f32, 4>(e20v.x, e20v.y, e20v.z, e20v.w);
                let e01a = array<f32, 4>(e01v.x, e01v.y, e01v.z, e01v.w);
                for (var q: u32 = 0u; q < 4u; q += 1u) {
                    let e12 = e12a[q]; let e20 = e20a[q]; let e01 = e01a[q];
                    if (inside_top_left(e12, ts.e0.x, ts.e0.y)
                        && inside_top_left(e20, ts.e1.x, ts.e1.y)
                        && inside_top_left(e01, ts.e2.x, ts.e2.y)) {
                        let sSum = e12 + e20 + e01;
                        let zi = sSum * ts.e0.w;
                        if (sSum > 0.0 && zi > zInv[q]) {
                            let invS = 1.0 / sSum;
                            zInv[q] = zi; primId[q] = slot;
                            hitPos[q] = (e12 * invS) * ts.p0.xyz + (e20 * invS) * ts.p1.xyz + (e01 * invS) * ts.p2.xyz;
                            hitNrm[q] = ts.nrmRect.xyz;
                        }
                    }
                }
            } else {
                let sp = c6SphSlots[slot - numTriSlot];
                for (var q: u32 = 0u; q < 4u; q += 1u) {
                    let res = cga_sphere_ray_hit(sp.cenRad.xyz, sp.cenRad.w, subDirs[q], zNear);
                    if (res.x > 0.5 && res.z > zInv[q]) {
                        zInv[q] = res.z; primId[q] = slot; hitPos[q] = res.y * subDirs[q];
                    }
                }
            }
        }
        workgroupBarrier();
    }

    // Out-of-bounds guard strictly OUTSIDE uniform barrier loop!
    if (px >= c6Params.u0.x || py >= c6Params.u0.y) { return; }

    let dispMode = c6Params.u1.x;
    let aaMode   = c6Params.u1.y;
    let gradY    = f32(py) / max(1.0, hF);
    // HDR linear studio backdrop calibrated so Reinhard + Gamma yields warm book-paper #f3f0ea -> #e6e2da
    let bgLin    = mix(vec3<f32>(8.2, 7.1, 5.2), vec3<f32>(3.8, 3.3, 2.5), gradY);
    var finalSrgb = vec3<f32>(0.0);

    if (dispMode == 0u || dispMode == 2u) {
        let overlay = (dispMode == 2u) || ((c6Params.u1.w & 4u) != 0u);
        var linCols = array<vec3<f32>, 4>(bgLin, bgLin, bgLin, bgLin);
        if (aaMode == 2u) {
            if (primId[0] != 0xFFFFFFFFu) {
                let c0 = shade_hit_linear(primId[0], hitPos[0], hitNrm[0], primId[0] >= numTriSlot, overlay);
                linCols[0] = c0; linCols[1] = c0; linCols[2] = c0; linCols[3] = c0;
            }
        } else if (aaMode == 1u) {
            for (var q: u32 = 0u; q < 4u; q += 1u) {
                if (primId[q] != 0xFFFFFFFFu) {
                    linCols[q] = shade_hit_linear(primId[q], hitPos[q], hitNrm[q], primId[q] >= numTriSlot, overlay);
                }
            }
        } else {
            // Default 2x2 MSAA-equivalent shading: 1/4 shadow rays (@RST.TileShadeDef(2))
            var cacheId  = array<u32, 4>(0xFFFFFFFFu, 0xFFFFFFFFu, 0xFFFFFFFFu, 0xFFFFFFFFu);
            var cacheCol = array<vec3<f32>, 4>(bgLin, bgLin, bgLin, bgLin);
            var nCache: u32 = 0u;
            for (var q: u32 = 0u; q < 4u; q += 1u) {
                let pid = primId[q];
                if (pid == 0xFFFFFFFFu) { continue; }
                var found = false; var col = bgLin;
                for (var c: u32 = 0u; c < nCache; c += 1u) {
                    if (cacheId[c] == pid) { col = cacheCol[c]; found = true; break; }
                }
                if (!found) {
                    col = shade_hit_linear(pid, hitPos[q], hitNrm[q], pid >= numTriSlot, overlay);
                    cacheId[nCache] = pid; cacheCol[nCache] = col; nCache += 1u;
                }
                linCols[q] = col;
            }
        }
        let linAvg = 0.25 * (linCols[0] + linCols[1] + linCols[2] + linCols[3]);
        finalSrgb = vec3<f32>(
            tone_gamma_scalar(2.2, linAvg.x),
            tone_gamma_scalar(2.2, linAvg.y),
            tone_gamma_scalar(2.2, linAvg.z)
        );
    } else if (dispMode == 1u) {
        // Mode 1: 16x16 Tile Binning Load Heatmap (k_t = rEnd - rStart)
        let kTile = f32(select(0u, rEnd - rStart, rEnd > rStart));
        let heat  = heatmap_ramp(kTile / 24.0);
        var shadeHint = 0.92;
        if (primId[0] != 0xFFFFFFFFu) {
            var nW = hitNrm[0];
            if (primId[0] >= numTriSlot) {
                let sp = c6SphSlots[primId[0] - numTriSlot];
                nW = safe_norm3(unit_motor_apply_dir(c6Bodies.camMotor, safe_norm3(hitPos[0] - sp.cenRad.xyz, vec3<f32>(0.0, 1.0, 0.0))), vec3<f32>(0.0, 1.0, 0.0));
            }
            shadeHint = 0.72 + 0.28 * max(0.0, dot(nW, normalize(vec3<f32>(0.45, 0.80, 0.38))));
        }
        finalSrgb = heat * shadeHint;
        if (lid.x == 0u || lid.y == 0u) { finalSrgb = mix(finalSrgb, vec3<f32>(0.18, 0.20, 0.24), 0.34); }
    } else {
        // Mode 3: Shared Reverse-Z Depth (f / z_hit) & OBB x CGA Sphere Seam Contours
        var colAcc = vec3<f32>(0.0);
        for (var q: u32 = 0u; q < 4u; q += 1u) {
            if (primId[q] == 0xFFFFFFFFu) {
                colAcc += vec3<f32>(0.10, 0.12, 0.16);
            } else {
                let zi    = zInv[q];
                let dNorm = clamp((zi - 0.14) / 0.56, 0.0, 1.0);
                let cNear = vec3<f32>(0.96, 0.88, 0.66);
                let cMid  = vec3<f32>(0.16, 0.64, 0.62);
                let cFar  = vec3<f32>(0.14, 0.20, 0.42);
                var dc    = select(mix(cMid, cNear, (dNorm - 0.5) * 2.0), mix(cFar, cMid, dNorm * 2.0), dNorm < 0.5);
                let ring  = abs(fract(zi * 18.0) - 0.5);
                let cont  = select(1.0, 0.72, ring < 0.055);
                if (primId[q] >= numTriSlot) { dc = mix(dc, vec3<f32>(0.95, 0.58, 0.26), 0.24); }
                colAcc += dc * cont;
            }
        }
        finalSrgb = 0.25 * colAcc;
    }

    if ((c6Params.u1.w & 1u) != 0u && dispMode != 1u) {
        if (lid.x == 0u || lid.y == 0u) { finalSrgb = mix(finalSrgb, vec3<f32>(0.10, 0.46, 0.42), 0.30); }
    }
    c6OutPixels[py * c6Params.u0.x + px] = pack_rgba8(finalSrgb);
}

// ==========================================================================
// STAGE D1: Zero-Atomic 96 B Telemetry Aggregation (for Async Readback)
//           (@ENG.AsyncTelemetry, 3,072 B <= 3,720 B ShMem, 6 storage bufs)
// ==========================================================================
@group(0) @binding(0) var<uniform> d1Params: FrameParams;
@group(0) @binding(1) var<storage, read> d1Bodies: BodySoA;
@group(0) @binding(2) var<storage, read> d1Mfs: ManifoldBuf;
@group(0) @binding(3) var<storage, read> d1Buck: ColorBucketsBuf;
@group(0) @binding(4) var<storage, read> d1Ranges: array<TileRange>;
@group(0) @binding(5) var<storage, read> d1Meta: PipeMeta;
@group(0) @binding(6) var<storage, read_write> d1Tel: TelemetryOut;

var<workgroup> wgD1MaxLoad:  array<u32, 256>; // 1,024 B
var<workgroup> wgD1NonEmpty: array<u32, 256>; // 1,024 B
var<workgroup> wgD1SumLoad:  array<u32, 256>; // 1,024 B (Total == 3,072 B <= 3,720 B)

@compute @workgroup_size(256, 1, 1)
fn stage_d1_telemetry_pack(@builtin(local_invocation_id) lidV: vec3<u32>) {
    let lid      = lidV.x;
    let numTiles = d1Params.u0.z * d1Params.u0.w;
    var locMax: u32 = 0u; var locNE: u32 = 0u; var locSum: u32 = 0u;
    for (var t: u32 = lid; t < numTiles; t += 256u) {
        let r = d1Ranges[t];
        let k = select(0u, r.end - r.start, r.end > r.start);
        locMax = max(locMax, k);
        locNE += select(0u, 1u, k > 0u);
        locSum += k;
    }
    wgD1MaxLoad[lid]  = locMax;
    wgD1NonEmpty[lid] = locNE;
    wgD1SumLoad[lid]  = locSum;
    for (var stride: u32 = 128u; stride > 0u; stride = stride >> 1u) {
        workgroupBarrier();
        if (lid < stride) {
            wgD1MaxLoad[lid]  = max(wgD1MaxLoad[lid],  wgD1MaxLoad[lid + stride]);
            wgD1NonEmpty[lid] = wgD1NonEmpty[lid] + wgD1NonEmpty[lid + stride];
            wgD1SumLoad[lid]  = wgD1SumLoad[lid]  + wgD1SumLoad[lid + stride];
        }
    }
    workgroupBarrier();
    if (lid == 0u) {
        let nB  = min(d1Bodies.metaU.x, MAX_BODIES);
        let nMf = min(d1Mfs.header.x, MAX_MANIFOLDS);
        var maxPen: f32 = 0.0; var minJR: f32 = 0.0;
        for (var m: u32 = 0u; m < nMf; m += 1u) {
            maxPen = max(maxPen, d1Mfs.manifolds[m].normW.w);
            minJR  = min(minJR,  d1Mfs.manifolds[m].pts[0u].aux.w);
        }
        var maxUErr: f32 = 0.0; var totKE: f32 = 0.0; var jacDiv: f32 = d1Bodies.ikState1.z;
        for (var b: u32 = 0u; b < nB; b += 1u) {
            let role = u32(d1Bodies.bE[b].w + 0.5);
            if (role != 1u && role != 2u) { continue; }
            let sn = study_norm(d1Bodies.m[b]);
            let uErr = abs(sn.x - 1.0) + abs(sn.y);
            maxUErr = max(maxUErr, uErr);
            if (role != 1u) { continue; }
            let pC = unit_motor_apply_point(d1Bodies.m[b], vec3<f32>(0.0));
            if (!(abs(pC.x) < 22.0 && abs(pC.y) < 22.0 && abs(pC.z) < 22.0) || !(sn.x > 1e-4 && sn.x < 1e4)) {
                jacDiv = 1.0;
            } else {
                totKE += kinetic_energy_b(d1Bodies.iner[b], Bivector(d1Bodies.bE[b].xyz, d1Bodies.bI[b].xyz));
            }
        }
        let topIdx = min(u32(d1Bodies.ikState0.z + 0.5), max(nB, 1u) - 1u);
        let topY   = unit_motor_apply_point(d1Bodies.m[topIdx], vec3<f32>(0.0)).y;
        d1Tel.m0 = vec4<f32>(d1Bodies.ikState0.y, topY, maxPen, maxUErr);
        d1Tel.m1 = vec4<f32>(totKE, minJR, d1Bodies.ikState1.x, d1Bodies.ikState1.y);
        d1Tel.m2 = vec4<f32>(f32(nMf), f32(d1Buck.header0.x), f32(d1Buck.header1.x), f32(d1Buck.header1.w));
        d1Tel.m3 = vec4<f32>(f32(d1Buck.header1.y), f32(d1Buck.header0.w), f32(d1Buck.header0.z), jacDiv);
        d1Tel.m4 = vec4<f32>(f32(d1Meta.clampedPairs), f32(wgD1SumLoad[0]), f32(wgD1MaxLoad[0]), f32(wgD1NonEmpty[0]));
        d1Tel.m5 = vec4<f32>(f32(numTiles), f32(d1Meta.activeTriSlots), f32(d1Meta.activeSphSlots), f32(d1Meta.split2Count));
    }
}

// ==========================================================================
// Fullscreen Swapchain Blit (presents Stage C6 compute framebuffer)
// ==========================================================================
@group(0) @binding(0) var<uniform> blitParams: FrameParams;
@group(0) @binding(1) var<storage, read> blitPixels: array<u32>;

@vertex
fn vs_fullscreen(@builtin(vertex_index) vid: u32) -> @builtin(position) vec4<f32> {
    var p = array<vec2<f32>, 3>(vec2<f32>(-1.0, -1.0), vec2<f32>(3.0, -1.0), vec2<f32>(-1.0, 3.0));
    return vec4<f32>(p[vid], 0.0, 1.0);
}

@fragment
fn fs_blit(@builtin(position) fragPos: vec4<f32>) -> @location(0) vec4<f32> {
    let px = min(u32(fragPos.x), blitParams.u0.x - 1u);
    let py = min(u32(fragPos.y), blitParams.u0.y - 1u);
    let packed = blitPixels[py * blitParams.u0.x + px];
    let r = f32(packed & 0xFFu) / 255.0;
    let g = f32((packed >> 8u) & 0xFFu) / 255.0;
    let b = f32((packed >> 16u) & 0xFFu) / 255.0;
    return vec4<f32>(r, g, b, 1.0);
}
