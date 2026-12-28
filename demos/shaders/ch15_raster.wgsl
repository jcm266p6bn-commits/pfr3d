// ==========================================================================
// DEMO.Ch15Rast: Zero-Atomic 6-Stage BMF Tiled Compute-Shader Rasterizer
// Generated directly from Haskell SSOT (Pfr3d.Codegen.Ch15Rast).
// DO NOT HAND-EDIT: regenerate with `make -C haskell gen-ch15`.
//
// Static Invariants Enforced by Pfr3d.Verify.ADD:
//   * ZERO atomic types / atomic* builtins (@GPU.ModelDef(4))
//   * ZERO mat2x2..mat4x4 matrices (@ADD.CapSeal(2))
//   * Bitwise-antisymmetric pinnedAddR 2x2 edges (@RST.Watertight)
//   * Stage 6 workgroup memory == 3,720 B <= 4 KB < 16 KB (@RST.WorkCost(2))
// ==========================================================================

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

struct FrameParams {
    width:       u32,
    height:      u32,
    tilesX:      u32,
    tilesY:      u32,
    numTris:     u32,
    numSpheres:  u32,
    numTriSlots: u32,
    totalSlots:  u32,
    displayMode: u32,
    aaMode:      u32,
    maxPairs:    u32,
    flags:       u32,
    zNear:       f32,
    focal:       f32,
    simTime:     f32,
    camYaw:      f32,
    camPitch:    f32,
    camDist:     f32,
    lightYaw:    f32,
    shadowBias:  f32,
};

struct RadixPassUniform {
    bitShift: u32,
    pad0:     u32,
    pad1:     u32,
    pad2:     u32,
};

struct RigidBody {
    motor:     Motor,       // 32 B
    halfOrRad: vec4<f32>,   // xyz = OBB half extents (or x = sphere radius), w = kind (0=OBB, 1=Sph)
    albedoRg:  vec4<f32>,   // rgb = albedo, w = roughness
    matExtra:  vec4<f32>,   // x = f0, y = bodyTag, z = 0, w = 0
}; // 80 B

struct TlasNode {
    bMin:        vec3<f32>,
    leftOrBody:  i32,
    bMax:        vec3<f32>,
    rightOrLeaf: i32,
}; // 32 B (@RST.RefSpecDef(2))

struct SceneData {
    camMotor:   Motor,                // 32 B
    camRev:     Motor,                // 32 B
    camPos:     vec4<f32>,            // 16 B
    lightPos:   vec4<f32>,            // 16 B
    lightCol:   vec4<f32>,            // 16 B
    numBodies:  u32,
    numNodes:   u32,
    pad0:       u32,
    pad1:       u32,
    bodies:     array<RigidBody, 16>, // 1280 B
    tlasNodes:  array<TlasNode, 32>,  // 1024 B
}; // 2432 B

// Exact 112-byte ABI per triangle slot (@RST.RefSpecDef(2), @RST.WorkCost(2))
struct TriSlot {
    e0:      vec4<f32>, // (a12, b12, c12, invVtet)
    e1:      vec4<f32>, // (a20, b20, c20, bitcast<f32>(meta))
    e2:      vec4<f32>, // (a01, b01, c01, roughness)
    p0:      vec4<f32>, // (p0_cam.xyz, f0)
    p1:      vec4<f32>, // (p1_cam.xyz, 0.0)
    p2:      vec4<f32>, // (p2_cam.xyz, 0.0)
    nrmRect: vec4<f32>, // (n_world.xyz, bitcast<f32>(packedRect))
}; // 7 * 16 = 112 B

struct SphSlot {
    cenRad:  vec4<f32>, // (c_cam.xyz, radius)
    albedoR: vec4<f32>, // (albedo.rgb, roughness)
    extra:   vec4<f32>, // (f0, bitcast<f32>(bodyIdx), bitcast<f32>(packedRect), bitcast<f32>(active))
}; // 48 B

struct TileRange {
    start: u32,
    end:   u32,
}; // 8 B (@RST.RefSpecDef(2))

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

struct TelemetryOut {
    data: array<u32, 16>,
}; // 64 B

// ==========================================================================
// Layer 1 (RatAlg) Kernels — Compiled from Haskell Pfr3d.* (ZERO sqrt/trig/mat)
// ==========================================================================
// @PGA.StudyInv: Motor reversion M~
fn motor_rev(m: Motor) -> Motor {
    return Motor(
        vec4<f32>(m.q0.x, (-m.q0.y), (-m.q0.z), (-m.q0.w)),
        vec4<f32>((-m.q1.x), (-m.q1.y), (-m.q1.z), m.q1.w)
    );
}

// @PGA.ProjMotor: 16-basis derived geometric product of even multivectors
fn motor_mul(a: Motor, b: Motor) -> Motor {
    return Motor(
        vec4<f32>(((((a.q0.x * b.q0.x) - (a.q0.w * b.q0.w)) - (a.q0.y * b.q0.y)) - (a.q0.z * b.q0.z)), ((((a.q0.w * b.q0.z) + (a.q0.x * b.q0.y)) + (a.q0.y * b.q0.x)) - (a.q0.z * b.q0.w)), ((((a.q0.x * b.q0.z) + (a.q0.y * b.q0.w)) + (a.q0.z * b.q0.x)) - (a.q0.w * b.q0.y)), ((((a.q0.w * b.q0.x) + (a.q0.x * b.q0.w)) + (a.q0.z * b.q0.y)) - (a.q0.y * b.q0.z))),
        vec4<f32>(((((((((a.q0.w * b.q1.y) + (a.q0.x * b.q1.x)) + (a.q1.x * b.q0.x)) + (a.q1.z * b.q0.z)) - (a.q0.y * b.q1.w)) - (a.q0.z * b.q1.z)) - (a.q1.w * b.q0.y)) - (a.q1.y * b.q0.w)), ((((((((a.q0.x * b.q1.y) + (a.q0.y * b.q1.z)) + (a.q1.x * b.q0.w)) + (a.q1.y * b.q0.x)) - (a.q0.w * b.q1.x)) - (a.q0.z * b.q1.w)) - (a.q1.w * b.q0.z)) - (a.q1.z * b.q0.y)), ((((((((a.q0.x * b.q1.z) + (a.q0.z * b.q1.x)) + (a.q1.y * b.q0.y)) + (a.q1.z * b.q0.x)) - (a.q0.w * b.q1.w)) - (a.q0.y * b.q1.y)) - (a.q1.w * b.q0.w)) - (a.q1.x * b.q0.z)), ((((((((a.q0.w * b.q1.z) + (a.q0.x * b.q1.w)) + (a.q0.y * b.q1.x)) + (a.q0.z * b.q1.y)) + (a.q1.w * b.q0.x)) + (a.q1.x * b.q0.y)) + (a.q1.y * b.q0.z)) + (a.q1.z * b.q0.w)))
    );
}

// @PGA.CayleyStep: Exact rational unit Cayley map U(dB) = C^2 (C C~)^{-1} (zero sqrt)
fn cayley_step(db: Bivector) -> Motor {
    let t0: f32 = (0.25 * db.e.x);
    let t1: f32 = (t0 * t0);
    let t2: f32 = (0.25 * db.e.y);
    let t3: f32 = (t2 * t2);
    let t4: f32 = (0.25 * db.e.z);
    let t5: f32 = (t4 * t4);
    let t6: f32 = (((1.0 - t1) - t3) - t5);
    let t7: f32 = (1.0 / (((1.0 + t1) + t3) + t5));
    let t8: f32 = (0.5 * db.e.x);
    let t9: f32 = (0.5 * db.e.y);
    let t10: f32 = (0.5 * db.e.z);
    let t11: f32 = (t0 * (0.25 * db.i.x));
    let t12: f32 = (t2 * (0.25 * db.i.y));
    let t13: f32 = (t4 * (0.25 * db.i.z));
    let t14: f32 = ((2.0 * ((t11 + t12) + t13)) * (t7 * t7));
    return Motor(
        vec4<f32>((t6 * t7), (-(t8 * t7)), (-(t9 * t7)), (-(t10 * t7))),
        vec4<f32>(((t8 * t14) - ((0.5 * db.i.x) * t7)), ((t9 * t14) - ((0.5 * db.i.y) * t7)), ((t10 * t14) - ((0.5 * db.i.z) * t7)), (((((2.0 * t11) + (2.0 * t12)) + (2.0 * t13)) * t7) + (t6 * t14)))
    );
}

// @PGA.MotorPreserv: Sandwich action M P M~ on unit 3D point (zero 4x4 matrices)
fn unit_motor_apply_point(m: Motor, p: vec3<f32>) -> vec3<f32> {
    let t0: f32 = (((m.q1.x + (m.q0.z * p.z)) - (m.q0.w * p.y)) - (m.q0.x * p.x));
    let t1: f32 = ((((m.q0.x * p.y) + (m.q0.y * p.z)) - m.q1.y) - (m.q0.w * p.x));
    let t2: f32 = ((((m.q0.w * p.z) + (m.q0.y * p.x)) + (m.q0.z * p.y)) - m.q1.w);
    let t3: f32 = (((m.q1.z + (m.q0.y * p.y)) - (m.q0.x * p.z)) - (m.q0.z * p.x));
    return vec3<f32>((-((((((((m.q0.w * m.q1.y) + (m.q0.x * m.q1.x)) + (m.q0.x * t0)) + (m.q0.y * m.q1.w)) - (m.q0.w * t1)) - (m.q0.y * t2)) - (m.q0.z * m.q1.z)) - (m.q0.z * t3))), ((((((((m.q0.w * m.q1.x) + (m.q0.w * t0)) + (m.q0.x * t1)) + (m.q0.z * t2)) - (m.q0.x * m.q1.y)) - (m.q0.y * m.q1.z)) - (m.q0.y * t3)) - (m.q0.z * m.q1.w)), (-((((((((m.q0.w * m.q1.w) + (m.q0.x * m.q1.z)) + (m.q0.x * t3)) + (m.q0.y * t1)) + (m.q0.z * m.q1.x)) + (m.q0.z * t0)) - (m.q0.w * t2)) - (m.q0.y * m.q1.y))));
}

// @PGA.MotorPreserv: Sandwich action M D(v) M~ on ideal direction vector
fn unit_motor_apply_dir(m: Motor, v: vec3<f32>) -> vec3<f32> {
    let t0: f32 = (((m.q0.z * v.z) - (m.q0.w * v.y)) - (m.q0.x * v.x));
    let t1: f32 = (((m.q0.x * v.y) + (m.q0.y * v.z)) - (m.q0.w * v.x));
    let t2: f32 = (((m.q0.w * v.z) + (m.q0.y * v.x)) + (m.q0.z * v.y));
    let t3: f32 = (((m.q0.y * v.y) - (m.q0.x * v.z)) - (m.q0.z * v.x));
    return vec3<f32>((-((((m.q0.x * t0) - (m.q0.w * t1)) - (m.q0.y * t2)) - (m.q0.z * t3))), ((((m.q0.w * t0) + (m.q0.x * t1)) + (m.q0.z * t2)) - (m.q0.y * t3)), (-((((m.q0.x * t3) + (m.q0.y * t1)) + (m.q0.z * t0)) - (m.q0.w * t2))));
}

// @PGA.Incidence(2): Signed incidence (Pi v P)_0 = a x + b y + c z + d
fn plane_join_unit_point(pl: vec4<f32>, p: vec3<f32>) -> f32 {
    return (((pl.w + (p.x * pl.x)) + (p.y * pl.y)) + (p.z * pl.z));
}

// @PGA.ClipEdge & @RST.ClipTwoSlot: Lexicographically normalized shared-edge near-clip intersection
fn clip_edge_pt(zNear: f32, pa: vec3<f32>, pb: vec3<f32>) -> vec3<f32> {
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

// @PGA.ProjAABB: Matrix-free perspective projection pnorm((O v P) ^ Pi_img)
fn proj_image_point(focal: f32, p: vec3<f32>) -> vec2<f32> {
    let t0: f32 = (1.0 / p.z);
    return vec2<f32>(((focal * p.x) * t0), ((focal * p.y) * t0));
}

// @PGA.CullEdgeDef: Signed 6x tetrahedron volume V_tet = (O v P_0 v P_1 v P_2)_0
fn tetra_vol(p0: vec3<f32>, p1: vec3<f32>, p2: vec3<f32>) -> f32 {
    return (((p2.y * ((p0.z * p1.x) - (p0.x * p1.z))) - (p2.x * ((p0.z * p1.y) - (p0.y * p1.z)))) - (p2.z * ((p0.y * p1.x) - (p0.x * p1.y))));
}

// @PGA.CullEdgeDef & @RST.Watertight: Vertex-order-normalized side plane Pi_{ij} = O v P_i v P_j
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

// @PGA.CullEdgeDef: Linear edge-function coefficients (a, b, c) on Pi_img
fn edge_coeffs_img(focal: f32, pl: vec4<f32>) -> vec3<f32> {
    return vec3<f32>(pl.x, pl.y, (pl.w + (focal * pl.z)));
}

// @RST.Watertight: Order-pinned (@pinnedAddR@) affine conversion to pixel-space edge coeffs
fn edge_coeffs_to_pixel(ec: vec3<f32>, sPx: f32, u0: f32, v0: f32) -> vec3<f32> {
    return vec3<f32>((ec.x * sPx), (ec.y * sPx), (((ec.x * u0) + (ec.y * v0)) + ec.z));
}

// @RST.Watertight & @ADD.CSESound(3): Bitwise-antisymmetric pinnedAddR 2x2 subsample edge evaluation
fn eval_edge_pinned_2x2(ec: vec3<f32>, xc: f32, yc: f32) -> vec4<f32> {
    let t0: f32 = (((ec.x * xc) + (ec.y * yc)) + ec.z);
    let t1: f32 = (0.25 * ec.x);
    let t2: f32 = (t0 + (-t1));
    let t3: f32 = (0.25 * ec.y);
    let t4: f32 = (-t3);
    let t5: f32 = (t0 + t1);
    return vec4<f32>((t2 + t4), (t5 + t4), (t2 + t3), (t5 + t3));
}

// @PGA.TopLeft: Exact Top-Left shared-edge inclusion rule
fn inside_top_left(e: f32, a: f32, b: f32) -> bool {
    return ((e > 0.0) || ((e == 0.0) && ((a > 0.0) || ((a == 0.0) && (b > 0.0)))));
}

// @RST.GpuBVHDef(1) & @PHY.OBBDef: Rational 3-axis support-radius world AABB half-extents (no 8 corners)
fn obb_world_aabb_half(m: Motor, h: vec3<f32>) -> vec3<f32> {
    let t0: f32 = (m.q0.w * m.q0.w);
    let t1: f32 = (m.q0.z * m.q0.z);
    let t2: f32 = (m.q0.x * m.q0.x);
    let t3: f32 = (m.q0.y * m.q0.y);
    let t4: f32 = (((t0 + t1) - t2) - t3);
    let t5: f32 = (-t4);
    let t6: f32 = select(t5, t4, (t5 < 0.0));
    let t7: f32 = (2.0 * (m.q0.w * m.q0.x));
    let t8: f32 = (2.0 * (m.q0.y * m.q0.z));
    let t9: f32 = (t7 + t8);
    let t10: f32 = select(t9, (-t9), (t9 < 0.0));
    let t11: f32 = (2.0 * (m.q0.x * m.q0.z));
    let t12: f32 = (2.0 * (m.q0.w * m.q0.y));
    let t13: f32 = (t11 - t12);
    let t14: f32 = (-t13);
    let t15: f32 = select(t14, t13, (t14 < 0.0));
    let t16: f32 = (t8 - t7);
    let t17: f32 = select(t16, (-t16), (t16 < 0.0));
    let t18: f32 = (((t2 + t1) - t0) - t3);
    let t19: f32 = select(t18, (-t18), (t18 < 0.0));
    let t20: f32 = (2.0 * (m.q0.w * m.q0.z));
    let t21: f32 = (2.0 * (m.q0.x * m.q0.y));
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

// @PGA.RayDef: Oriented finite 2-blade ray l = P_0 v D paired with origin P_0
fn make_ray_pair(p0: vec3<f32>, d: vec3<f32>) -> RayPair {
    return RayPair(
        Bivector(vec3<f32>(d.x, d.y, d.z), vec3<f32>(((d.z * p0.y) - (d.y * p0.z)), (-((d.z * p0.x) - (d.x * p0.z))), ((d.y * p0.x) - (d.x * p0.y)))),
        vec3<f32>(p0.x, p0.y, p0.z),
        0.0
    );
}

// @PGA.RayParam(3) & @RND.TwoLevelShadow(1): Motor-inverted ray pullback M~ (l, P_0) M
fn unit_motor_pullback_ray(m: Motor, r: RayPair) -> RayPair {
    let t0: f32 = (((m.q0.y * r.line.e.z) - (m.q0.w * r.line.e.x)) - (m.q0.x * r.line.e.y));
    let t1: f32 = (((m.q0.x * r.line.e.x) + (m.q0.z * r.line.e.z)) - (m.q0.w * r.line.e.y));
    let t2: f32 = (((m.q0.w * r.line.e.z) + (m.q0.y * r.line.e.x)) + (m.q0.z * r.line.e.y));
    let t3: f32 = (((m.q0.x * r.line.e.z) + (m.q0.y * r.line.e.y)) - (m.q0.z * r.line.e.x));
    let t4: f32 = ((((((m.q0.x * r.line.i.x) + (m.q0.z * r.line.i.z)) + (m.q1.y * r.line.e.z)) - (m.q0.w * r.line.i.y)) - (m.q1.w * r.line.e.x)) - (m.q1.z * r.line.e.y));
    let t5: f32 = ((((((m.q0.w * r.line.i.z) + (m.q0.y * r.line.i.x)) + (m.q0.z * r.line.i.y)) + (m.q1.x * r.line.e.x)) + (m.q1.y * r.line.e.y)) + (m.q1.z * r.line.e.z));
    let t6: f32 = ((((((m.q0.x * r.line.i.z) + (m.q0.y * r.line.i.y)) + (m.q1.x * r.line.e.y)) - (m.q0.z * r.line.i.x)) - (m.q1.w * r.line.e.z)) - (m.q1.y * r.line.e.x));
    let t7: f32 = ((((((m.q0.w * r.line.i.x) + (m.q0.x * r.line.i.y)) + (m.q1.z * r.line.e.x)) - (m.q0.y * r.line.i.z)) - (m.q1.w * r.line.e.y)) - (m.q1.x * r.line.e.z));
    let t8: f32 = (((m.q1.y + (m.q0.w * r.origin.x)) + (m.q0.x * r.origin.y)) - (m.q0.y * r.origin.z));
    let t9: f32 = ((((m.q0.w * r.origin.y) - m.q1.x) - (m.q0.x * r.origin.x)) - (m.q0.z * r.origin.z));
    let t10: f32 = ((((m.q0.z * r.origin.x) - m.q1.z) - (m.q0.x * r.origin.z)) - (m.q0.y * r.origin.y));
    let t11: f32 = (((m.q1.w + (m.q0.w * r.origin.z)) + (m.q0.y * r.origin.x)) + (m.q0.z * r.origin.y));
    return RayPair(
        Bivector(vec3<f32>(((((m.q0.w * t0) + (m.q0.x * t1)) + (m.q0.y * t2)) + (m.q0.z * t3)), (-((((m.q0.x * t0) + (m.q0.y * t3)) - (m.q0.w * t1)) - (m.q0.z * t2))), ((((m.q0.w * t2) + (m.q0.x * t3)) - (m.q0.y * t0)) - (m.q0.z * t1))), vec3<f32>(((((((((m.q0.x * t4) + (m.q0.y * t5)) + (m.q0.z * t6)) + (m.q1.x * t2)) + (m.q1.y * t3)) + (m.q1.z * t0)) - (m.q0.w * t7)) - (m.q1.w * t1)), ((((((((m.q0.w * t4) + (m.q0.x * t7)) + (m.q0.z * t5)) + (m.q1.w * t0)) + (m.q1.y * t2)) + (m.q1.z * t1)) - (m.q0.y * t6)) - (m.q1.x * t3)), ((((((((m.q0.w * t5) + (m.q0.x * t6)) + (m.q0.y * t7)) + (m.q1.z * t2)) - (m.q0.z * t4)) - (m.q1.w * t3)) - (m.q1.x * t0)) - (m.q1.y * t1)))),
        vec3<f32>((-((((((((m.q0.w * m.q1.y) + (m.q0.w * t8)) + (m.q0.x * t9)) + (m.q0.z * t10)) - (m.q0.x * m.q1.x)) - (m.q0.y * m.q1.w)) - (m.q0.y * t11)) - (m.q0.z * m.q1.z))), ((((((((m.q0.w * m.q1.x) + (m.q0.x * m.q1.y)) + (m.q0.x * t8)) + (m.q0.y * t10)) + (m.q0.z * m.q1.w)) + (m.q0.z * t11)) - (m.q0.w * t9)) - (m.q0.y * m.q1.z)), (-((((((((m.q0.x * t10) + (m.q0.z * m.q1.x)) - (m.q0.w * m.q1.w)) - (m.q0.w * t11)) - (m.q0.x * m.q1.z)) - (m.q0.y * m.q1.y)) - (m.q0.y * t8)) - (m.q0.z * t9)))),
        0.0
    );
}

// @PGA.RaySlab: Rational AABB slab intersection returning vec3(hit01, tEnter, tExit)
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

// @RND.MicrofacetDef(3): Schlick Fresnel F_Sch(mu, F_0)
fn fresnel_schlick(mu: f32, f0: f32) -> f32 {
    let t0: f32 = select(mu, 0.0, (0.0 >= mu));
    let t1: f32 = select(t0, 1.0, (1.0 <= t0));
    let t2: f32 = (1.0 - t1);
    let t3: f32 = (t2 * t2);
    return (f0 + ((1.0 - f0) * (t2 * (t3 * t3))));
}

// @RND.ToneGammaLaw: Reinhard tone mapping T(x) = x / (1 + x)
fn reinhard_tone(x: f32) -> f32 {
    let t0: f32 = select(x, 0.0, (0.0 >= x));
    let t1: f32 = (t0 / (1.0 + t0));
    return t1;
}


// ==========================================================================
// Layer 2 (RealAlg) Kernels — Compiled from Haskell Pfr3d.* (sqrt ONLY, ZERO trig/mat)
// ==========================================================================
// @RST.CGAPrimitive(1): Exact tangent-cone screen AABB vec4(uMin, vMin, uMax, vMax) for c.z > r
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

// @RST.CGAPrimitive(2) & @CGA.RaySphere: Analytic CGA sphere camera hit vec4(hit01, tNear, zInv, 0.0)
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

// @CGA.RaySphere & @NSA.UnlockPointPair(4): Local BLAS analytic CGA sphere shadow hit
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

// @RND.MicrofacetDef(2): Smith masking G_1(w; alpha)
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

// @RND.MicrofacetDef(2): Singularity-free Heitz visibility V_GGX = G_2 / (4 ndi ndo)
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
// Layer 3 (TransAlg) Kernels — Compiled from Haskell Pfr3d.* (ZERO mat4x4)
// ==========================================================================
// @RND.MicrofacetDef(1): GGX Trowbridge-Reitz NDF D_GGX(h; alpha)
fn ggx_ndf(alpha: f32, ndh: f32) -> f32 {
    let t0: f32 = (alpha * alpha);
    let t1: f32 = select(ndh, 0.0, (0.0 >= ndh));
    let t2: f32 = (1.0 + ((t0 - 1.0) * (t1 * t1)));
    let t3: f32 = (t0 / (3.141592654 * (t2 * t2)));
    let t4: f32 = select(0.0, t3, (ndh > 0.0));
    return t4;
}

// @RND.MicrofacetDef(4): Cook-Torrance GGX-Smith-Schlick specular BRDF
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

// @RND.ToneGammaLaw: Strictly concave Reinhard + Gamma display map phi(x) = Gamma(T(x))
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
// Pure PGA Camera & Scene Helpers (ZERO mat4x4, ZERO atomic)
// ==========================================================================

fn make_translator(tx: f32, ty: f32, tz: f32) -> Motor {
    return Motor(vec4<f32>(1.0, 0.0, 0.0, 0.0), vec4<f32>(-0.5 * tx, -0.5 * ty, -0.5 * tz, 0.0));
}

// 4-step rational Cayley rotation about single axis (exact 360-deg coverage without trig!)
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
    let off = unit_motor_apply_dir(mOrbit, vec3<f32>(0.0, 0.0, dist));
    let camPos = lookAt + off;
    return motor_mul(make_translator(camPos.x, camPos.y, camPos.z), motor_mul(mOrbit, mFlipX));
}

fn pack_rect(tx0: u32, ty0: u32, tx1: u32, ty1: u32) -> u32 {
    return (tx0 & 0xFFu) | ((ty0 & 0xFFu) << 8u) | ((tx1 & 0xFFu) << 16u) | ((ty1 & 0xFFu) << 24u);
}

fn make_tlas_union(a: TlasNode, b: TlasNode, leftIdx: i32, rightIdx: i32) -> TlasNode {
    let aEmpty = a.bMin.x > a.bMax.x;
    let bEmpty = b.bMin.x > b.bMax.x;
    if (aEmpty && bEmpty) {
        return TlasNode(vec3<f32>(1e30), leftIdx, vec3<f32>(-1e30), rightIdx);
    }
    if (aEmpty) {
        return TlasNode(b.bMin, leftIdx, b.bMax, rightIdx);
    }
    if (bEmpty) {
        return TlasNode(a.bMin, leftIdx, a.bMax, rightIdx);
    }
    return TlasNode(min(a.bMin, b.bMin), leftIdx, max(a.bMax, b.bMax), rightIdx);
}

// ==========================================================================
// Stage 0: Dynamic PGA Scene Update + Preorder Flat TLAS Build (11 Bodies)
// Disjoint R/W: writes sceneOut only (1 storage buffer)
// ==========================================================================

@group(0) @binding(0) var<uniform> s0Params: FrameParams;
@group(0) @binding(1) var<storage, read_write> s0Scene: SceneData;

@compute @workgroup_size(1, 1, 1)
fn stage0_scene_tlas() {
    let t = s0Params.simTime;
    let showSph = (s0Params.flags & 4u) != 0u;

    // Pure PGA camera orbiting around center of studio showcase
    let lookAt = vec3<f32>(0.0, 0.72, 0.05);
    let camM = make_camera_motor(s0Params.camYaw, s0Params.camPitch, s0Params.camDist, lookAt);
    let camR = motor_rev(camM);
    let camP = unit_motor_apply_point(camM, vec3<f32>(0.0, 0.0, 0.0));
    s0Scene.camMotor = camM;
    s0Scene.camRev   = camR;
    s0Scene.camPos   = vec4<f32>(camP, 1.0);

    // Point light orbiting cleanly above scene (calibrated for Reinhard + Gamma)
    let lAng = s0Params.lightYaw;
    let lPos = vec3<f32>(4.6 * cos(lAng), 5.8, 4.6 * sin(lAng));
    s0Scene.lightPos = vec4<f32>(lPos, 1.0);
    s0Scene.lightCol = vec4<f32>(22.0, 20.8, 19.0, 1.0);
    s0Scene.numBodies = 11u;
    s0Scene.numNodes  = 21u;

    // --- 6 Rigid OBBs (indices 0..5) ---
    // Body 0: Central tumbling OBB (pierced by CGA analytic sphere 6!)
    let r0a = cayley_4step_y(0.55 * t + 0.62);
    let r0b = cayley_4step_x(0.38 * t + 0.35);
    let r0c = cayley_step(Bivector(vec3<f32>(0.0, 0.0, 0.25 * sin(0.7 * t)), vec3<f32>(0.0)));
    let m0  = motor_mul(make_translator(-0.18, 0.92 + 0.08 * sin(1.1 * t), 0.05), motor_mul(r0a, motor_mul(r0b, r0c)));
    s0Scene.bodies[0] = RigidBody(m0, vec4<f32>(0.56, 0.56, 0.56, 0.0), vec4<f32>(0.18, 0.55, 0.52, 0.34), vec4<f32>(0.06, 0.0, 0.0, 0.0));

    // Body 1: Tall left architectural pillar (casts long shadow across subdivided floor)
    let m1 = motor_mul(make_translator(-1.72, 0.95, -0.58), cayley_4step_y(-0.42));
    s0Scene.bodies[1] = RigidBody(m1, vec4<f32>(0.34, 0.95, 0.34, 0.0), vec4<f32>(0.84, 0.56, 0.24, 0.42), vec4<f32>(0.05, 1.0, 0.0, 0.0));

    // Body 2: Near-camera rotating cube (straddles z_near cleanly when slider moves!)
    let m2 = motor_mul(make_translator(1.38, 0.54, 1.62), motor_mul(cayley_4step_y(-0.48 * t + 0.48), cayley_4step_x(0.28)));
    s0Scene.bodies[2] = RigidBody(m2, vec4<f32>(0.44, 0.44, 0.44, 0.0), vec4<f32>(0.76, 0.36, 0.32, 0.36), vec4<f32>(0.06, 2.0, 0.0, 0.0));

    // Body 3: Stepped pedestal lower block (back-right)
    let m3 = motor_mul(make_translator(1.55, 0.28, -1.05), cayley_4step_y(0.22));
    s0Scene.bodies[3] = RigidBody(m3, vec4<f32>(0.68, 0.28, 0.58, 0.0), vec4<f32>(0.30, 0.45, 0.72, 0.46), vec4<f32>(0.05, 3.0, 0.0, 0.0));

    // Body 4: Stepped pedestal upper block (stacked neatly on Body 3)
    let m4 = motor_mul(make_translator(1.52, 0.86, -1.02), cayley_4step_y(0.68 + 0.22 * sin(0.6 * t)));
    s0Scene.bodies[4] = RigidBody(m4, vec4<f32>(0.42, 0.30, 0.42, 0.0), vec4<f32>(0.42, 0.65, 0.44, 0.38), vec4<f32>(0.06, 4.0, 0.0, 0.0));

    // Body 5: Angled rear bar casting crisp diagonal shadow
    let m5 = motor_mul(make_translator(-0.35, 0.38, -1.78), motor_mul(cayley_4step_y(0.32), cayley_4step_x(0.22)));
    s0Scene.bodies[5] = RigidBody(m5, vec4<f32>(0.85, 0.22, 0.28, 0.0), vec4<f32>(0.58, 0.42, 0.66, 0.40), vec4<f32>(0.05, 5.0, 0.0, 0.0));

    // --- 5 Local CGA Analytic Spheres (indices 6..10) ---
    // Body 6: Analytic CGA sphere directly piercing Body 0 (shared Reverse-Z seam!)
    let s6Pos = vec3<f32>(0.32 + 0.14 * cos(0.9 * t), 0.96, 0.30 + 0.12 * sin(0.9 * t));
    s0Scene.bodies[6] = RigidBody(make_translator(s6Pos.x, s6Pos.y, s6Pos.z), vec4<f32>(0.58, 0.0, 0.0, 1.0), vec4<f32>(0.85, 0.34, 0.28, 0.18), vec4<f32>(0.52, 6.0, 0.0, 0.0));

    // Body 7: Glossy metallic CGA sphere hovering above pedestal
    let s7Pos = vec3<f32>(1.52, 1.62 + 0.12 * sin(1.3 * t), -1.02);
    s0Scene.bodies[7] = RigidBody(make_translator(s7Pos.x, s7Pos.y, s7Pos.z), vec4<f32>(0.40, 0.0, 0.0, 1.0), vec4<f32>(0.88, 0.72, 0.32, 0.14), vec4<f32>(0.84, 7.0, 0.0, 0.0));

    // Body 8: Orbital CGA sphere sweeping across studio
    let s8Pos = vec3<f32>(-1.35 + 0.55 * cos(0.75 * t), 1.38 + 0.18 * sin(1.5 * t), 0.78 + 0.42 * sin(0.75 * t));
    s0Scene.bodies[8] = RigidBody(make_translator(s8Pos.x, s8Pos.y, s8Pos.z), vec4<f32>(0.36, 0.0, 0.0, 1.0), vec4<f32>(0.20, 0.58, 0.82, 0.16), vec4<f32>(0.76, 8.0, 0.0, 0.0));

    // Body 9: Floor-submerged analytic CGA sphere (sphere-vs-floor Reverse-Z seam)
    let s9Pos = vec3<f32>(-0.98, 0.14, 1.32);
    s0Scene.bodies[9] = RigidBody(make_translator(s9Pos.x, s9Pos.y, s9Pos.z), vec4<f32>(0.48, 0.0, 0.0, 1.0), vec4<f32>(0.18, 0.68, 0.48, 0.22), vec4<f32>(0.42, 9.0, 0.0, 0.0));

    // Body 10: Near-plane clip test CGA sphere
    let s10Pos = vec3<f32>(0.12, 0.46, 2.02);
    s0Scene.bodies[10] = RigidBody(make_translator(s10Pos.x, s10Pos.y, s10Pos.z), vec4<f32>(0.38, 0.0, 0.0, 1.0), vec4<f32>(0.68, 0.42, 0.78, 0.20), vec4<f32>(0.58, 10.0, 0.0, 0.0));

    // Build per-body world AABBs using @RST.GpuBVHDef(1) rational 3-axis support radii!
    var leafBox: array<TlasNode, 11>;
    for (var bi: u32 = 0u; bi < 11u; bi++) {
        let b = s0Scene.bodies[bi];
        let c = unit_motor_apply_point(b.motor, vec3<f32>(0.0));
        var h: vec3<f32>;
        if (b.halfOrRad.w < 0.5) {
            h = obb_world_aabb_half(b.motor, b.halfOrRad.xyz);
            leafBox[bi] = TlasNode(c - h, i32(bi), c + h, -1);
        } else if (showSph) {
            let r = b.halfOrRad.x;
            h = vec3<f32>(r, r, r);
            leafBox[bi] = TlasNode(c - h, i32(bi), c + h, -1);
        } else {
            // Empty inverted box sentinel (bMin.x > bMax.x) skipped by make_tlas_union & shadow_any_hit_tlas
            leafBox[bi] = TlasNode(vec3<f32>(1e30), i32(bi), vec3<f32>(-1e30), -1);
        }
    }

    // Preorder flattened balanced TLAS (21 nodes, depth 4 <= 31, @RST.GpuBVHDef(2)):
    //   0 -> (1, 12)
    //   1 -> (2, 7)      | 2 -> (3, 4) [4->(5,6)]      | 7 -> (8, 9) [9->(10,11)]
    //   12 -> (13, 16)   | 13 -> (14, 15)              | 16 -> (17, 18) [18->(19,20)]
    // Leaves: 3=b0, 5=b6, 6=b9, 8=b1, 10=b8, 11=b5, 14=b2, 15=b10, 17=b3, 19=b4, 20=b7
    s0Scene.tlasNodes[3]  = leafBox[0];
    s0Scene.tlasNodes[5]  = leafBox[6];
    s0Scene.tlasNodes[6]  = leafBox[9];
    s0Scene.tlasNodes[4]  = make_tlas_union(s0Scene.tlasNodes[5], s0Scene.tlasNodes[6], 5, 6);
    s0Scene.tlasNodes[2]  = make_tlas_union(s0Scene.tlasNodes[3], s0Scene.tlasNodes[4], 3, 4);
    s0Scene.tlasNodes[8]  = leafBox[1];
    s0Scene.tlasNodes[10] = leafBox[8];
    s0Scene.tlasNodes[11] = leafBox[5];
    s0Scene.tlasNodes[9]  = make_tlas_union(s0Scene.tlasNodes[10], s0Scene.tlasNodes[11], 10, 11);
    s0Scene.tlasNodes[7]  = make_tlas_union(s0Scene.tlasNodes[8], s0Scene.tlasNodes[9], 8, 9);
    s0Scene.tlasNodes[1]  = make_tlas_union(s0Scene.tlasNodes[2], s0Scene.tlasNodes[7], 2, 7);
    s0Scene.tlasNodes[14] = leafBox[2];
    s0Scene.tlasNodes[15] = leafBox[10];
    s0Scene.tlasNodes[13] = make_tlas_union(s0Scene.tlasNodes[14], s0Scene.tlasNodes[15], 14, 15);
    s0Scene.tlasNodes[17] = leafBox[3];
    s0Scene.tlasNodes[19] = leafBox[4];
    s0Scene.tlasNodes[20] = leafBox[7];
    s0Scene.tlasNodes[18] = make_tlas_union(s0Scene.tlasNodes[19], s0Scene.tlasNodes[20], 19, 20);
    s0Scene.tlasNodes[16] = make_tlas_union(s0Scene.tlasNodes[17], s0Scene.tlasNodes[18], 17, 18);
    s0Scene.tlasNodes[12] = make_tlas_union(s0Scene.tlasNodes[13], s0Scene.tlasNodes[16], 13, 16);
    s0Scene.tlasNodes[0]  = make_tlas_union(s0Scene.tlasNodes[1], s0Scene.tlasNodes[12], 1, 12);
}

// ==========================================================================
// Stage 1: Fused Geometry Setup (@ADD.PassFusion(3), @RST.ClipTwoSlot,
//          @RST.Watertight pinnedAddR coeffs, @RST.CGAPrimitive(1) AABB)
// Disjoint R/W: reads s1Scene; writes s1TriSlots, s1SphSlots, s1SlotCounts
// ==========================================================================

@group(0) @binding(0) var<uniform> s1Params: FrameParams;
@group(0) @binding(1) var<storage, read> s1Scene: SceneData;
@group(0) @binding(2) var<storage, read_write> s1TriSlots: array<TriSlot>;
@group(0) @binding(3) var<storage, read_write> s1SphSlots: array<SphSlot>;
@group(0) @binding(4) var<storage, read_write> s1SlotCounts: array<u32>;

// Indexed CW-from-outside OBB corner topology (shared vertices bit-identical!)
fn obb_corner_sign(idx: u32) -> vec3<f32> {
    let sx = select(-1.0, 1.0, (idx & 1u) != 0u);
    let sy = select(-1.0, 1.0, (idx & 2u) != 0u);
    let sz = select(-1.0, 1.0, (idx & 4u) != 0u);
    return vec3<f32>(sx, sy, sz);
}

const OBB_TRI_IDX = array<vec3<u32>, 12>(
    vec3<u32>(4u, 7u, 5u), vec3<u32>(4u, 6u, 7u), // +Z
    vec3<u32>(1u, 2u, 0u), vec3<u32>(1u, 3u, 2u), // -Z
    vec3<u32>(5u, 3u, 1u), vec3<u32>(5u, 7u, 3u), // +X
    vec3<u32>(0u, 6u, 4u), vec3<u32>(0u, 2u, 6u), // -X
    vec3<u32>(6u, 3u, 7u), vec3<u32>(6u, 2u, 3u), // +Y
    vec3<u32>(0u, 5u, 1u), vec3<u32>(0u, 4u, 5u)  // -Y
);

fn write_tri_slot(
    slotIdx: u32,
    q0: vec3<f32>, q1: vec3<f32>, q2: vec3<f32>,
    nWorld: vec3<f32>,
    bodyIdx: u32, srcTriId: u32, subSlot: u32,
    roughness: f32, f0: f32,
    sPx: f32, u0: f32, v0: f32
) {
    let vTet = tetra_vol(q0, q1, q2);
    if (vTet <= 1e-12) {
        s1SlotCounts[slotIdx] = 0u;
        return;
    }
    // @PGA.ProjAABB: matrix-free perspective projection
    let wF = f32(s1Params.width);
    let hF = f32(s1Params.height);
    let invS = 0.5 * hF;
    let uv0 = proj_image_point(s1Params.focal, q0);
    let uv1 = proj_image_point(s1Params.focal, q1);
    let uv2 = proj_image_point(s1Params.focal, q2);
    let x0 = uv0.x * invS + 0.5 * wF; let y0 = uv0.y * invS + 0.5 * hF;
    let x1 = uv1.x * invS + 0.5 * wF; let y1 = uv1.y * invS + 0.5 * hF;
    let x2 = uv2.x * invS + 0.5 * wF; let y2 = uv2.y * invS + 0.5 * hF;
    let minX = min(x0, min(x1, x2)); let maxX = max(x0, max(x1, x2));
    let minY = min(y0, min(y1, y2)); let maxY = max(y0, max(y1, y2));
    let pxMin = i32(floor(minX)); let pxMax = i32(floor(maxX));
    let pyMin = i32(floor(minY)); let pyMax = i32(floor(maxY));
    let wI = i32(s1Params.width); let hI = i32(s1Params.height);
    if (pxMax < 0 || pyMax < 0 || pxMin >= wI || pyMin >= hI) {
        s1SlotCounts[slotIdx] = 0u;
        return;
    }
    let tXMaxBound = i32(s1Params.tilesX) - 1;
    let tYMaxBound = i32(s1Params.tilesY) - 1;
    let tx0 = u32(clamp(pxMin >> 4, 0, tXMaxBound));
    let ty0 = u32(clamp(pyMin >> 4, 0, tYMaxBound));
    let tx1 = u32(clamp(min(wI - 1, pxMax) >> 4, 0, tXMaxBound));
    let ty1 = u32(clamp(min(hI - 1, pyMax) >> 4, 0, tYMaxBound));
    if (tx1 < tx0 || ty1 < ty0) {
        s1SlotCounts[slotIdx] = 0u;
        return;
    }
    // Vertex-order-normalized pixel edge coeffs using @pinnedAddR@ (@RST.Watertight)
    let e12 = edge_coeffs_to_pixel(edge_coeffs_img(s1Params.focal, edge_plane_ordered(q1, q2)), sPx, u0, v0);
    let e20 = edge_coeffs_to_pixel(edge_coeffs_img(s1Params.focal, edge_plane_ordered(q2, q0)), sPx, u0, v0);
    let e01 = edge_coeffs_to_pixel(edge_coeffs_img(s1Params.focal, edge_plane_ordered(q0, q1)), sPx, u0, v0);
    let slotMeta = ((bodyIdx & 0xFFu) << 16u) | ((srcTriId & 0x7FFFu) << 1u) | (subSlot & 1u);
    let rect = pack_rect(tx0, ty0, tx1, ty1);
    s1TriSlots[slotIdx] = TriSlot(
        vec4<f32>(e12, 1.0 / vTet),
        vec4<f32>(e20, bitcast<f32>(slotMeta)),
        vec4<f32>(e01, roughness),
        vec4<f32>(q0, f0),
        vec4<f32>(q1, 0.0),
        vec4<f32>(q2, 0.0),
        vec4<f32>(nWorld, bitcast<f32>(rect))
    );
    s1SlotCounts[slotIdx] = (tx1 - tx0 + 1u) * (ty1 - ty0 + 1u);
}

@compute @workgroup_size(64, 1, 1)
fn stage1_geometry_setup(@builtin(global_invocation_id) gid: vec3<u32>) {
    let idx = gid.x;
    let numTris = s1Params.numTris;
    let numSph  = s1Params.numSpheres;
    if (idx >= numTris + numSph) { return; }

    let camRev = s1Scene.camRev;
    let hF = f32(s1Params.height);
    let wF = f32(s1Params.width);
    let sPx = 2.0 / hF;
    let u0  = -0.5 * wF * sPx;
    let v0  = -0.5 * hF * sPx;

    if (idx < numTris) {
        var pw0: vec3<f32>; var pw1: vec3<f32>; var pw2: vec3<f32>;
        var nWorld: vec3<f32>;
        var bodyIdx: u32 = 255u;
        var rough: f32 = 0.56;
        var f0: f32 = 0.04;

        if (idx < 128u) {
            // Pre-subdivided 8x8 floor grid (128 watertight shared-edge triangles)
            let quadId = idx >> 1u;
            let gx = quadId & 7u;
            let gz = quadId >> 3u;
            let x0 = -3.8 + f32(gx) * 0.95;
            let x1 = -3.8 + f32(gx + 1u) * 0.95;
            let z0 = -3.8 + f32(gz) * 0.95;
            let z1 = -3.8 + f32(gz + 1u) * 0.95;
            let p00 = vec3<f32>(x0, 0.0, z0);
            let p10 = vec3<f32>(x1, 0.0, z0);
            let p11 = vec3<f32>(x1, 0.0, z1);
            let p01 = vec3<f32>(x0, 0.0, z1);
            if ((idx & 1u) == 0u) {
                pw0 = p00; pw1 = p10; pw2 = p11;
            } else {
                pw0 = p00; pw1 = p11; pw2 = p01;
            }
            nWorld = vec3<f32>(0.0, 1.0, 0.0);
        } else {
            // 6 Rigid OBBs x 12 watertight shared-edge triangles
            let localT = idx - 128u;
            bodyIdx = localT / 12u;
            let fTri = localT % 12u;
            let b = s1Scene.bodies[bodyIdx];
            let h = b.halfOrRad.xyz;
            let ti = OBB_TRI_IDX[fTri];
            pw0 = unit_motor_apply_point(b.motor, obb_corner_sign(ti.x) * h);
            pw1 = unit_motor_apply_point(b.motor, obb_corner_sign(ti.y) * h);
            pw2 = unit_motor_apply_point(b.motor, obb_corner_sign(ti.z) * h);
            nWorld = normalize(cross(pw2 - pw0, pw1 - pw0));
            rough = b.albedoRg.w;
            f0 = b.matExtra.x;
        }

        // Camera-space transform via PGA Motor sandwich (@PGA.MotorPreserv)
        let c0 = unit_motor_apply_point(camRev, pw0);
        let c1 = unit_motor_apply_point(camRev, pw1);
        let c2 = unit_motor_apply_point(camRev, pw2);

        // Fixed 2-slot near-plane clipping (@RST.ClipTwoSlot)
        let piNear = vec4<f32>(0.0, 0.0, 1.0, -s1Params.zNear);
        let d0 = plane_join_unit_point(piNear, c0);
        let d1 = plane_join_unit_point(piNear, c1);
        let d2 = plane_join_unit_point(piNear, c2);
        let pts = array<vec3<f32>, 3>(c0, c1, c2);
        let ins = array<bool, 3>(d0 >= 0.0, d1 >= 0.0, d2 >= 0.0);
        var poly: array<vec3<f32>, 4>;
        var nV: u32 = 0u;
        for (var e: u32 = 0u; e < 3u; e++) {
            let ne = (e + 1u) % 3u;
            if (ins[e] && ins[ne]) {
                poly[nV] = pts[ne]; nV += 1u;
            } else if (ins[e] && !ins[ne]) {
                poly[nV] = clip_edge_pt(s1Params.zNear, pts[e], pts[ne]); nV += 1u;
            } else if (!ins[e] && ins[ne]) {
                poly[nV] = clip_edge_pt(s1Params.zNear, pts[e], pts[ne]); nV += 1u;
                poly[nV] = pts[ne]; nV += 1u;
            }
        }
        let slot0 = 2u * idx;
        let slot1 = slot0 + 1u;
        if (nV >= 3u) {
            write_tri_slot(slot0, poly[0], poly[1], poly[2], nWorld, bodyIdx, idx, 0u, rough, f0, sPx, u0, v0);
        } else {
            s1SlotCounts[slot0] = 0u;
        }
        if (nV == 4u) {
            write_tri_slot(slot1, poly[0], poly[2], poly[3], nWorld, bodyIdx, idx, 1u, rough, f0, sPx, u0, v0);
        } else {
            s1SlotCounts[slot1] = 0u;
        }
    } else {
        // Local CGA Analytic Sphere slot setup (@RST.CGAPrimitive(1))
        let sphIdx  = idx - numTris;
        let slotIdx = s1Params.numTriSlots + sphIdx;
        let bodyIdx = 6u + sphIdx;
        let showSph = (s1Params.flags & 4u) != 0u;
        if (!showSph) {
            s1SphSlots[sphIdx].extra.w = bitcast<f32>(0u);
            s1SlotCounts[slotIdx] = 0u;
            return;
        }
        let b = s1Scene.bodies[bodyIdx];
        let r = b.halfOrRad.x;
        let cWorld = unit_motor_apply_point(b.motor, vec3<f32>(0.0));
        let cCam   = unit_motor_apply_point(camRev, cWorld);
        if (cCam.z + r < s1Params.zNear) {
            s1SphSlots[sphIdx].extra.w = bitcast<f32>(0u);
            s1SlotCounts[slotIdx] = 0u;
            return;
        }
        var tx0: u32 = 0u; var ty0: u32 = 0u;
        var tx1: u32 = s1Params.tilesX - 1u; var ty1: u32 = s1Params.tilesY - 1u;
        if (cCam.z > r + 1e-4) {
            let uv = cga_sphere_tangent_aabb(s1Params.focal, cCam, r);
            let invS = 0.5 * hF;
            let pxMin = i32(floor(uv.x * invS + 0.5 * wF));
            let pyMin = i32(floor(uv.y * invS + 0.5 * hF));
            let pxMax = i32(floor(uv.z * invS + 0.5 * wF));
            let pyMax = i32(floor(uv.w * invS + 0.5 * hF));
            let wI = i32(s1Params.width); let hI = i32(s1Params.height);
            if (pxMax < 0 || pyMax < 0 || pxMin >= wI || pyMin >= hI) {
                s1SphSlots[sphIdx].extra.w = bitcast<f32>(0u);
                s1SlotCounts[slotIdx] = 0u;
                return;
            }
            let tXM = i32(s1Params.tilesX) - 1;
            let tYM = i32(s1Params.tilesY) - 1;
            tx0 = u32(clamp(pxMin >> 4, 0, tXM));
            ty0 = u32(clamp(pyMin >> 4, 0, tYM));
            tx1 = u32(clamp(min(wI - 1, pxMax) >> 4, 0, tXM));
            ty1 = u32(clamp(min(hI - 1, pyMax) >> 4, 0, tYM));
        }
        let rect = pack_rect(tx0, ty0, tx1, ty1);
        s1SphSlots[sphIdx] = SphSlot(
            vec4<f32>(cCam, r),
            b.albedoRg,
            vec4<f32>(b.matExtra.x, bitcast<f32>(bodyIdx), bitcast<f32>(rect), bitcast<f32>(1u))
        );
        s1SlotCounts[slotIdx] = (tx1 - tx0 + 1u) * (ty1 - ty0 + 1u);
    }
}

// ==========================================================================
// Stage 2: Slot Count Exclusive Blelloch Scan + Indirect Dispatch Prep
// (@GPU.HierScan Phase 1 for M <= 512, 2,048 B workgroup mem, atomic 0)
// Disjoint R/W: reads s2Counts; writes s2Offsets, s2Meta, s2Indirect
// ==========================================================================

@group(0) @binding(0) var<uniform> s2Params: FrameParams;
@group(0) @binding(1) var<storage, read> s2Counts: array<u32>;
@group(0) @binding(2) var<storage, read_write> s2Offsets: array<u32>;
@group(0) @binding(3) var<storage, read_write> s2Meta: PipeMeta;
@group(0) @binding(4) var<storage, read_write> s2Indirect: IndirectArgs;

var<workgroup> wgS2Scan: array<u32, 512>; // 2,048 B

@compute @workgroup_size(256, 1, 1)
fn stage2_scan_slots(@builtin(local_invocation_id) lidV: vec3<u32>) {
    let lid = lidV.x;
    let m   = s2Params.totalSlots;
    let i0  = 2u * lid;
    let i1  = i0 + 1u;
    let c0  = select(0u, s2Counts[i0], i0 < m);
    let c1  = select(0u, s2Counts[i1], i1 < m);
    wgS2Scan[i0] = c0;
    wgS2Scan[i1] = c1;

    // Blelloch Up-Sweep (uniform control flow)
    var offset: u32 = 1u;
    for (var d: u32 = 256u; d > 0u; d = d >> 1u) {
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u;
            let bi = offset * (2u * lid + 2u) - 1u;
            wgS2Scan[bi] = wgS2Scan[bi] + wgS2Scan[ai];
        }
        offset = offset << 1u;
    }
    workgroupBarrier();
    if (lid == 0u) {
        let rawTot  = wgS2Scan[511u];
        let clamped = min(rawTot, s2Params.maxPairs);
        let rGroups = select(0u, (clamped + 255u) / 256u, clamped > 0u);
        let hLen    = 16u * rGroups;
        let hBlocks = select(0u, (hLen + 511u) / 512u, hLen > 0u);

        // Count active triangle slots, split-2 triangles & active CGA spheres (M <= 512)
        var actTri: u32 = 0u;
        var actSph: u32 = 0u;
        var spl2:   u32 = 0u;
        for (var ti: u32 = 0u; ti < s2Params.numTris; ti++) {
            let a = s2Counts[2u * ti] > 0u;
            let b = s2Counts[2u * ti + 1u] > 0u;
            if (a) { actTri += 1u; }
            if (b) { actTri += 1u; }
            if (a && b) { spl2 += 1u; }
        }
        for (var si: u32 = 0u; si < s2Params.numSpheres; si++) {
            if (s2Counts[s2Params.numTriSlots + si] > 0u) { actSph += 1u; }
        }

        s2Offsets[m] = rawTot;
        s2Meta.rawTotalPairs  = rawTot;
        s2Meta.clampedPairs   = clamped;
        s2Meta.overflowFlag   = select(0u, 1u, rawTot > s2Params.maxPairs);
        s2Meta.radixGroups    = rGroups;
        s2Meta.histLen        = hLen;
        s2Meta.histScanBlocks = hBlocks;
        s2Meta.activeTriSlots = actTri;
        s2Meta.activeSphSlots = actSph;
        s2Meta.split2Count    = spl2;

        s2Indirect.expandX   = rGroups; s2Indirect.expandY   = 1u; s2Indirect.expandZ   = 1u;
        s2Indirect.radixX    = rGroups; s2Indirect.radixY    = 1u; s2Indirect.radixZ    = 1u;
        s2Indirect.histScanX = hBlocks; s2Indirect.histScanY = 1u; s2Indirect.histScanZ = 1u;
        s2Indirect.rangeX    = rGroups; s2Indirect.rangeY    = 1u; s2Indirect.rangeZ    = 1u;

        wgS2Scan[511u] = 0u;
    }
    // Blelloch Down-Sweep (uniform control flow)
    for (var d: u32 = 1u; d < 512u; d = d << 1u) {
        offset = offset >> 1u;
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u;
            let bi = offset * (2u * lid + 2u) - 1u;
            let tmp = wgS2Scan[ai];
            wgS2Scan[ai] = wgS2Scan[bi];
            wgS2Scan[bi] = wgS2Scan[bi] + tmp;
        }
    }
    workgroupBarrier();
    if (i0 < m) { s2Offsets[i0] = wgS2Scan[i0]; }
    if (i1 < m) { s2Offsets[i1] = wgS2Scan[i1]; }
}

// ==========================================================================
// Stage 3: BMF Load-Balanced Binary-Search Parallel Expand (@GPU.ParExpand)
// Disjoint R/W: reads s3Offsets, s3TriSlots, s3SphSlots, s3Meta; writes s3KeysA
// ==========================================================================

@group(0) @binding(0) var<uniform> s3Params: FrameParams;
@group(0) @binding(1) var<storage, read> s3Offsets: array<u32>;
@group(0) @binding(2) var<storage, read> s3TriSlots: array<TriSlot>;
@group(0) @binding(3) var<storage, read> s3SphSlots: array<SphSlot>;
@group(0) @binding(4) var<storage, read> s3Meta: PipeMeta;
@group(0) @binding(5) var<storage, read_write> s3KeysA: array<u32>;

@compute @workgroup_size(256, 1, 1)
fn stage3_par_expand(@builtin(global_invocation_id) gidV: vec3<u32>) {
    let p = gidV.x;
    if (p >= s3Meta.clampedPairs || p >= s3Params.maxPairs) { return; }

    // Fixed-iteration ceil(log2(M + 1)) upper-bound binary search (zero warp divergence)
    var lo: u32 = 0u;
    var hi: u32 = s3Params.totalSlots;
    let maxIt: u32 = 32u - countLeadingZeros(s3Params.totalSlots);
    for (var it: u32 = 0u; it < maxIt; it++) {
        let mid = (lo + hi) >> 1u;
        if (s3Offsets[mid] <= p) {
            lo = mid + 1u;
        } else {
            hi = mid;
        }
    }
    let slotId = lo - 1u;
    let r = p - s3Offsets[slotId];
    var packedRect: u32;
    if (slotId < s3Params.numTriSlots) {
        packedRect = bitcast<u32>(s3TriSlots[slotId].nrmRect.w);
    } else {
        packedRect = bitcast<u32>(s3SphSlots[slotId - s3Params.numTriSlots].extra.z);
    }
    let tx0 = packedRect & 0xFFu;
    let ty0 = (packedRect >> 8u) & 0xFFu;
    let tx1 = (packedRect >> 16u) & 0xFFu;
    let wS  = tx1 - tx0 + 1u;
    let tx  = tx0 + (r % wS);
    let ty  = ty0 + (r / wS);
    let tileId = ty * s3Params.tilesX + tx;
    s3KeysA[p] = (tileId << 16u) | (slotId & 0xFFFFu);
}

// ==========================================================================
// Stage 4: Zero-Atomic 4-bit x 4-Pass Transposed Parallel Stable Radix Sort
//          + 3-Phase Multi-Workgroup Hierarchical Blelloch Scan (@GPU.RadixSort)
// ==========================================================================

// --- Stage 4a: Workgroup 16-bin indicator scan -> transposed blockCounts[d*G + g] ---
@group(0) @binding(0) var<uniform> s4aPass: RadixPassUniform;
@group(0) @binding(1) var<storage, read> s4aKeysIn: array<u32>;
@group(0) @binding(2) var<storage, read> s4aMeta: PipeMeta;
@group(0) @binding(3) var<storage, read_write> s4aBlockCounts: array<u32>;
@group(0) @binding(4) var<storage, read_write> s4aLocalRanks: array<u32>;

var<workgroup> wgS4aScan: array<u32, 256>; // 1,024 B

@compute @workgroup_size(256, 1, 1)
fn stage4a_radix_hist(
    @builtin(workgroup_id) wgIdV: vec3<u32>,
    @builtin(local_invocation_id) lidV: vec3<u32>
) {
    let g    = wgIdV.x;
    let lid  = lidV.x;
    let gid  = g * 256u + lid;
    let pLen = s4aMeta.clampedPairs;
    let gCnt = s4aMeta.radixGroups;
    let inR  = gid < pLen;
    var myDig: u32 = 99u;
    if (inR) {
        myDig = (s4aKeysIn[gid] >> s4aPass.bitShift) & 0xFu;
    }

    for (var d: u32 = 0u; d < 16u; d++) {
        wgS4aScan[lid] = select(0u, 1u, inR && myDig == d);
        var offset: u32 = 1u;
        for (var s: u32 = 128u; s > 0u; s = s >> 1u) {
            workgroupBarrier();
            if (lid < s) {
                let ai = offset * (2u * lid + 1u) - 1u;
                let bi = offset * (2u * lid + 2u) - 1u;
                wgS4aScan[bi] = wgS4aScan[bi] + wgS4aScan[ai];
            }
            offset = offset << 1u;
        }
        workgroupBarrier();
        if (lid == 0u && g < gCnt) {
            s4aBlockCounts[d * gCnt + g] = wgS4aScan[255u];
            wgS4aScan[255u] = 0u;
        }
        for (var s: u32 = 1u; s < 256u; s = s << 1u) {
            offset = offset >> 1u;
            workgroupBarrier();
            if (lid < s) {
                let ai = offset * (2u * lid + 1u) - 1u;
                let bi = offset * (2u * lid + 2u) - 1u;
                let tmp = wgS4aScan[ai];
                wgS4aScan[ai] = wgS4aScan[bi];
                wgS4aScan[bi] = wgS4aScan[bi] + tmp;
            }
        }
        workgroupBarrier();
        if (inR && myDig == d) {
            s4aLocalRanks[gid] = wgS4aScan[lid];
        }
        workgroupBarrier();
    }
}

// --- Stage 4b: @GPU.HierScan Phase 1 on transposed blockCounts[0..16*G-1] ---
@group(0) @binding(0) var<storage, read> s4bIn: array<u32>;
@group(0) @binding(1) var<storage, read> s4bMeta: PipeMeta;
@group(0) @binding(2) var<storage, read_write> s4bLocalScan: array<u32>;
@group(0) @binding(3) var<storage, read_write> s4bBlockSums: array<u32>;

var<workgroup> wgS4bScan: array<u32, 512>; // 2,048 B

@compute @workgroup_size(256, 1, 1)
fn stage4b_scan_blocks(
    @builtin(workgroup_id) wgIdV: vec3<u32>,
    @builtin(local_invocation_id) lidV: vec3<u32>
) {
    let wg  = wgIdV.x;
    let lid = lidV.x;
    let len = s4bMeta.histLen;
    let base = wg * 512u;
    let i0 = base + 2u * lid;
    let i1 = i0 + 1u;
    wgS4bScan[2u * lid]      = select(0u, s4bIn[i0], i0 < len);
    wgS4bScan[2u * lid + 1u] = select(0u, s4bIn[i1], i1 < len);

    var offset: u32 = 1u;
    for (var d: u32 = 256u; d > 0u; d = d >> 1u) {
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u;
            let bi = offset * (2u * lid + 2u) - 1u;
            wgS4bScan[bi] = wgS4bScan[bi] + wgS4bScan[ai];
        }
        offset = offset << 1u;
    }
    workgroupBarrier();
    if (lid == 0u) {
        s4bBlockSums[wg] = wgS4bScan[511u];
        wgS4bScan[511u] = 0u;
    }
    for (var d: u32 = 1u; d < 512u; d = d << 1u) {
        offset = offset >> 1u;
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u;
            let bi = offset * (2u * lid + 2u) - 1u;
            let tmp = wgS4bScan[ai];
            wgS4bScan[ai] = wgS4bScan[bi];
            wgS4bScan[bi] = wgS4bScan[bi] + tmp;
        }
    }
    workgroupBarrier();
    if (i0 < len) { s4bLocalScan[i0] = wgS4bScan[2u * lid]; }
    if (i1 < len) { s4bLocalScan[i1] = wgS4bScan[2u * lid + 1u]; }
}

// --- Stage 4c: @GPU.HierScan Phase 2 on histBlockSums[0..histScanBlocks-1] ---
@group(0) @binding(0) var<storage, read> s4cSums: array<u32>;
@group(0) @binding(1) var<storage, read> s4cMeta: PipeMeta;
@group(0) @binding(2) var<storage, read_write> s4cOffs: array<u32>;

var<workgroup> wgS4cScan: array<u32, 512>; // 2,048 B

@compute @workgroup_size(256, 1, 1)
fn stage4c_scan_sums(@builtin(local_invocation_id) lidV: vec3<u32>) {
    let lid = lidV.x;
    let len = s4cMeta.histScanBlocks;
    let i0  = 2u * lid;
    let i1  = i0 + 1u;
    wgS4cScan[i0] = select(0u, s4cSums[i0], i0 < len);
    wgS4cScan[i1] = select(0u, s4cSums[i1], i1 < len);

    var offset: u32 = 1u;
    for (var d: u32 = 256u; d > 0u; d = d >> 1u) {
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u;
            let bi = offset * (2u * lid + 2u) - 1u;
            wgS4cScan[bi] = wgS4cScan[bi] + wgS4cScan[ai];
        }
        offset = offset << 1u;
    }
    workgroupBarrier();
    if (lid == 0u) { wgS4cScan[511u] = 0u; }
    for (var d: u32 = 1u; d < 512u; d = d << 1u) {
        offset = offset >> 1u;
        workgroupBarrier();
        if (lid < d) {
            let ai = offset * (2u * lid + 1u) - 1u;
            let bi = offset * (2u * lid + 2u) - 1u;
            let tmp = wgS4cScan[ai];
            wgS4cScan[ai] = wgS4cScan[bi];
            wgS4cScan[bi] = wgS4cScan[bi] + tmp;
        }
    }
    workgroupBarrier();
    if (i0 < len) { s4cOffs[i0] = wgS4cScan[i0]; }
    if (i1 < len) { s4cOffs[i1] = wgS4cScan[i1]; }
}

// --- Stage 4d: @GPU.HierScan Phase 3 uniform block offset addition ---
@group(0) @binding(0) var<storage, read> s4dLocalScan: array<u32>;
@group(0) @binding(1) var<storage, read> s4dBlockOffs: array<u32>;
@group(0) @binding(2) var<storage, read> s4dMeta: PipeMeta;
@group(0) @binding(3) var<storage, read_write> s4dOutOffsets: array<u32>;

@compute @workgroup_size(256, 1, 1)
fn stage4d_add_offsets(
    @builtin(workgroup_id) wgIdV: vec3<u32>,
    @builtin(local_invocation_id) lidV: vec3<u32>
) {
    let wg  = wgIdV.x;
    let lid = lidV.x;
    let len = s4dMeta.histLen;
    let boff = s4dBlockOffs[wg];
    let i0 = wg * 512u + 2u * lid;
    let i1 = i0 + 1u;
    if (i0 < len) { s4dOutOffsets[i0] = s4dLocalScan[i0] + boff; }
    if (i1 < len) { s4dOutOffsets[i1] = s4dLocalScan[i1] + boff; }
}

// --- Stage 4e: Injective Ping-Pong Scatter (@GPU.RadixSort(2), atomic 0) ---
@group(0) @binding(0) var<uniform> s4ePass: RadixPassUniform;
@group(0) @binding(1) var<storage, read> s4eKeysIn: array<u32>;
@group(0) @binding(2) var<storage, read> s4eBlockOffs: array<u32>;
@group(0) @binding(3) var<storage, read> s4eLocalRanks: array<u32>;
@group(0) @binding(4) var<storage, read> s4eMeta: PipeMeta;
@group(0) @binding(5) var<storage, read_write> s4eKeysOut: array<u32>;

@compute @workgroup_size(256, 1, 1)
fn stage4e_radix_scatter(
    @builtin(workgroup_id) wgIdV: vec3<u32>,
    @builtin(local_invocation_id) lidV: vec3<u32>
) {
    let g   = wgIdV.x;
    let gid = g * 256u + lidV.x;
    if (gid >= s4eMeta.clampedPairs) { return; }
    let k   = s4eKeysIn[gid];
    let d   = (k >> s4ePass.bitShift) & 0xFu;
    let dst = s4eBlockOffs[d * s4eMeta.radixGroups + g] + s4eLocalRanks[gid];
    s4eKeysOut[dst] = k;
}

// ==========================================================================
// Stage 5: Tile Boundary Extraction & Zero-Atomic Telemetry Reduction
//          (@RST.TileBinning)
// ==========================================================================

@group(0) @binding(0) var<uniform> s5aParams: FrameParams;
@group(0) @binding(1) var<storage, read_write> s5aRanges: array<TileRange>;

@compute @workgroup_size(256, 1, 1)
fn stage5a_clear_ranges(@builtin(global_invocation_id) gidV: vec3<u32>) {
    let t = gidV.x;
    if (t < s5aParams.tilesX * s5aParams.tilesY) {
        s5aRanges[t] = TileRange(0u, 0u);
    }
}

@group(0) @binding(0) var<storage, read> s5bSortedKeys: array<u32>;
@group(0) @binding(1) var<storage, read> s5bMeta: PipeMeta;
@group(0) @binding(2) var<storage, read_write> s5bRanges: array<TileRange>;

@compute @workgroup_size(256, 1, 1)
fn stage5b_tile_ranges(@builtin(global_invocation_id) gidV: vec3<u32>) {
    let p = gidV.x;
    let n = s5bMeta.clampedPairs;
    if (p >= n) { return; }
    let t = s5bSortedKeys[p] >> 16u;
    if (p == 0u || (s5bSortedKeys[p - 1u] >> 16u) != t) {
        s5bRanges[t].start = p;
    }
    if (p + 1u == n || (s5bSortedKeys[p + 1u] >> 16u) != t) {
        s5bRanges[t].end = p + 1u;
    }
}

// Stage 5c: Zero-atomic parallel workgroup reduction of tile telemetry
@group(0) @binding(0) var<uniform> s5cParams: FrameParams;
@group(0) @binding(1) var<storage, read> s5cRanges: array<TileRange>;
@group(0) @binding(2) var<storage, read> s5cMeta: PipeMeta;
@group(0) @binding(3) var<storage, read_write> s5cTelemetry: TelemetryOut;

var<workgroup> wgMaxLoad:  array<u32, 256>; // 1,024 B
var<workgroup> wgNonEmpty: array<u32, 256>; // 1,024 B
var<workgroup> wgSumLoad:  array<u32, 256>; // 1,024 B

@compute @workgroup_size(256, 1, 1)
fn stage5c_telemetry_stats(@builtin(local_invocation_id) lidV: vec3<u32>) {
    let lid = lidV.x;
    let numTiles = s5cParams.tilesX * s5cParams.tilesY;
    var locMax: u32 = 0u;
    var locNE:  u32 = 0u;
    var locSum: u32 = 0u;
    for (var t: u32 = lid; t < numTiles; t += 256u) {
        let r = s5cRanges[t];
        let k = select(0u, r.end - r.start, r.end > r.start);
        locMax = max(locMax, k);
        locNE += select(0u, 1u, k > 0u);
        locSum += k;
    }
    wgMaxLoad[lid]  = locMax;
    wgNonEmpty[lid] = locNE;
    wgSumLoad[lid]  = locSum;
    for (var stride: u32 = 128u; stride > 0u; stride = stride >> 1u) {
        workgroupBarrier();
        if (lid < stride) {
            wgMaxLoad[lid]  = max(wgMaxLoad[lid],  wgMaxLoad[lid + stride]);
            wgNonEmpty[lid] = wgNonEmpty[lid] + wgNonEmpty[lid + stride];
            wgSumLoad[lid]  = wgSumLoad[lid]  + wgSumLoad[lid + stride];
        }
    }
    workgroupBarrier();
    if (lid == 0u) {
        s5cTelemetry.data[0]  = s5cMeta.rawTotalPairs;
        s5cTelemetry.data[1]  = s5cMeta.clampedPairs;
        s5cTelemetry.data[2]  = s5cMeta.overflowFlag;
        s5cTelemetry.data[3]  = s5cMeta.activeTriSlots;
        s5cTelemetry.data[4]  = s5cMeta.activeSphSlots;
        s5cTelemetry.data[5]  = s5cMeta.split2Count;
        s5cTelemetry.data[6]  = wgMaxLoad[0];
        s5cTelemetry.data[7]  = wgNonEmpty[0];
        s5cTelemetry.data[8]  = numTiles;
        s5cTelemetry.data[9]  = wgSumLoad[0];
        s5cTelemetry.data[10] = s5cParams.numTris;
        s5cTelemetry.data[11] = s5cParams.numSpheres;
        s5cTelemetry.data[12] = s5cMeta.radixGroups;
        s5cTelemetry.data[13] = s5cMeta.histScanBlocks;
        s5cTelemetry.data[14] = 21u;
        s5cTelemetry.data[15] = s5cParams.aaMode;
    }
}

// ==========================================================================
// Stage 6: 16x16 Tiled Compute-Shader Rasterizer & Shading
//          (@RST.TileKernelDef, @RST.Watertight, @RST.DepthInterp,
//           @RST.CGAPrimitive, @RST.GpuBVHDef, @RST.TileShadeDef)
// Workgroup memory: 32*112 + 32*4 + 8 == 3,720 B <= 4 KB < 16 KB!
// Disjoint R/W: 5 read buffers + 1 read_write pixel buffer (6 <= 8 limit)
// ==========================================================================

@group(0) @binding(0) var<uniform> s6Params: FrameParams;
@group(0) @binding(1) var<storage, read> s6Scene: SceneData;
@group(0) @binding(2) var<storage, read> s6TriSlots: array<TriSlot>;
@group(0) @binding(3) var<storage, read> s6SphSlots: array<SphSlot>;
@group(0) @binding(4) var<storage, read> s6SortedKeys: array<u32>;
@group(0) @binding(5) var<storage, read> s6TileRanges: array<TileRange>;
@group(0) @binding(6) var<storage, read_write> s6OutPixels: array<u32>;

var<workgroup> wgRangeStart: u32;              // 4 B
var<workgroup> wgRangeEnd:   u32;              // 4 B
var<workgroup> wgSlotIds:    array<u32, 32>;   // 128 B
var<workgroup> wgTris:       array<TriSlot, 32>; // 3,584 B (Total == 3,720 B!)

// Iterative fixed-stack (array<u32, 32>) flat TLAS/BLAS shadow ray (@RST.GpuBVHDef(3))
fn shadow_any_hit_tlas(pHitW: vec3<f32>, nW: vec3<f32>) -> bool {
    if ((s6Params.flags & 2u) == 0u) { return false; }
    let pBias = pHitW + s6Params.shadowBias * nW;
    let dir   = s6Scene.lightPos.xyz - pBias;
    let rayW  = make_ray_pair(pBias, dir);
    let tMin  = 0.001;
    let tMax  = 0.999;
    var stack: array<u32, 32>;
    stack[0] = 0u;
    var sp: u32 = 1u;
    while (sp > 0u) {
        sp -= 1u;
        let u = stack[sp];
        let node = s6Scene.tlasNodes[u];
        if (node.bMin.x > node.bMax.x) { continue; }
        let boxRes = ray_slab_intersect(rayW, node.bMin, node.bMax, tMin, tMax);
        if (boxRes.x < 0.5) { continue; }
        if (node.rightOrLeaf < 0) {
            let bi = u32(node.leftOrBody);
            let body = s6Scene.bodies[bi];
            let locRay = unit_motor_pullback_ray(body.motor, rayW);
            if (body.halfOrRad.w < 0.5) {
                let h = body.halfOrRad.xyz;
                let hitRes = ray_slab_intersect(locRay, -h, h, tMin, tMax);
                if (hitRes.x > 0.5) { return true; }
            } else if ((s6Params.flags & 4u) != 0u) {
                if (cga_sphere_shadow_hit(locRay, body.halfOrRad.x, tMin, tMax)) { return true; }
            }
        } else {
            stack[sp] = u32(node.rightOrLeaf); sp += 1u;
            stack[sp] = u32(node.leftOrBody);  sp += 1u;
        }
    }
    return false;
}

fn floor_albedo(pW: vec3<f32>) -> vec3<f32> {
    let gx = floor(pW.x / 0.95 + 4.0);
    let gz = floor(pW.z / 0.95 + 4.0);
    let chk = ((i32(gx) + i32(gz)) & 1) != 0;
    let fx = abs(fract(pW.x / 0.95 + 4.0) - 0.5);
    let fz = abs(fract(pW.z / 0.95 + 4.0) - 0.5);
    let gridLine = max(fx, fz) > 0.478;
    let baseC = select(vec3<f32>(0.88, 0.84, 0.76), vec3<f32>(0.70, 0.66, 0.58), chk);
    return select(baseC, vec3<f32>(0.42, 0.39, 0.35), gridLine);
}

fn pastel_hash_color(id: u32) -> vec3<f32> {
    let h = ((id * 2654435761u) >> 8u) & 0xFFFFFFu;
    let r = f32((h >> 16u) & 0xFFu) / 255.0;
    let g = f32((h >> 8u) & 0xFFu) / 255.0;
    let b = f32(h & 0xFFu) / 255.0;
    return vec3<f32>(0.32 + 0.54 * r, 0.34 + 0.50 * g, 0.36 + 0.50 * b);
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

fn shade_hit_linear(slotId: u32, pCam: vec3<f32>, nHintW: vec3<f32>, isSph: bool) -> vec3<f32> {
    let pW = unit_motor_apply_point(s6Scene.camMotor, pCam);
    var nW: vec3<f32>;
    var alb: vec3<f32>;
    var rough: f32;
    var f0: f32;
    if (isSph) {
        let sp = s6SphSlots[slotId - s6Params.numTriSlots];
        let nCam = normalize(pCam - sp.cenRad.xyz);
        nW = normalize(unit_motor_apply_dir(s6Scene.camMotor, nCam));
        alb = sp.albedoR.xyz;
        rough = sp.albedoR.w;
        f0 = sp.extra.x;
    } else {
        let ts = s6TriSlots[slotId];
        let slotMeta = bitcast<u32>(ts.e1.w);
        let bodyIdx = (slotMeta >> 16u) & 0xFFu;
        nW = normalize(nHintW);
        if (bodyIdx == 255u) {
            alb = floor_albedo(pW);
        } else {
            alb = s6Scene.bodies[bodyIdx].albedoRg.xyz;
        }
        rough = ts.e2.w;
        f0 = ts.p0.w;
    }
    let occ = shadow_any_hit_tlas(pW, nW);
    let vis = select(1.0, 0.0, occ);
    let wo = normalize(s6Scene.camPos.xyz - pW);
    let toL = s6Scene.lightPos.xyz - pW;
    let dist2 = max(dot(toL, toL), 0.001);
    let wi = toL / sqrt(dist2);
    let ndl = max(0.0, dot(nW, wi));
    let ndv = max(0.0, dot(nW, wo));
    // Bright studio hemisphere ambient + 1-bounce GGX-Smith-Schlick direct light
    let amb = (0.40 + 0.28 * (0.5 + 0.5 * nW.y)) * alb;
    let fSpec = select(0.0, brdf_ggx_cook_torrance(rough, f0, nW, wi, wo), ndv > 0.0);
    let fDiff = (1.0 - f0) * (1.0 / 3.14159265);
    let att   = (vis * ndl) / (1.0 + 0.022 * dist2);
    let lCol  = s6Scene.lightCol.xyz;
    return amb + (fDiff * alb + vec3<f32>(fSpec)) * lCol * att;
}

fn pack_rgba8(rgb: vec3<f32>) -> u32 {
    let c = clamp(rgb, vec3<f32>(0.0), vec3<f32>(1.0));
    let r = u32(c.x * 255.0 + 0.5);
    let g = u32(c.y * 255.0 + 0.5);
    let b = u32(c.z * 255.0 + 0.5);
    return r | (g << 8u) | (b << 16u) | (0xFFu << 24u);
}

@compute @workgroup_size(16, 16, 1)
fn stage6_tile_raster_shade(
    @builtin(workgroup_id) wgId: vec3<u32>,
    @builtin(local_invocation_id) lid: vec3<u32>,
    @builtin(local_invocation_index) lidx: u32
) {
    let tileId = wgId.y * s6Params.tilesX + wgId.x;
    if (lidx == 0u) {
        let rng = s6TileRanges[tileId];
        wgRangeStart = rng.start;
        wgRangeEnd   = rng.end;
    }
    // Promote tile range to WGSL uniform values (8 B workgroup mem)
    let rStart = workgroupUniformLoad(&wgRangeStart);
    let rEnd   = workgroupUniformLoad(&wgRangeEnd);

    let px = wgId.x * 16u + lid.x;
    let py = wgId.y * 16u + lid.y;
    let xc = f32(px) + 0.5;
    let yc = f32(py) + 0.5;
    let hF = f32(s6Params.height);
    let wF = f32(s6Params.width);
    let sPx = 2.0 / hF;
    let u0  = -0.5 * wF * sPx;
    let v0  = -0.5 * hF * sPx;
    let d0 = vec3<f32>((xc - 0.25) * sPx + u0, (yc - 0.25) * sPx + v0, s6Params.focal);
    let d1 = vec3<f32>((xc + 0.25) * sPx + u0, (yc - 0.25) * sPx + v0, s6Params.focal);
    let d2 = vec3<f32>((xc - 0.25) * sPx + u0, (yc + 0.25) * sPx + v0, s6Params.focal);
    let d3 = vec3<f32>((xc + 0.25) * sPx + u0, (yc + 0.25) * sPx + v0, s6Params.focal);
    let subDirs = array<vec3<f32>, 4>(d0, d1, d2, d3);

    // Register-resident 2x2 subsample buffers (zero global depth/G-buffer bandwidth!)
    var zInv   = array<f32, 4>(0.0, 0.0, 0.0, 0.0);
    var primId = array<u32, 4>(0xFFFFFFFFu, 0xFFFFFFFFu, 0xFFFFFFFFu, 0xFFFFFFFFu);
    var hitPos = array<vec3<f32>, 4>(vec3<f32>(0.0), vec3<f32>(0.0), vec3<f32>(0.0), vec3<f32>(0.0));
    var hitNrm = array<vec3<f32>, 4>(vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(0.0, 1.0, 0.0));

    let numTriSlots = s6Params.numTriSlots;
    for (var base: u32 = rStart; base < rEnd; base += 32u) {
        let count = min(32u, rEnd - base);
        if (lidx < count) {
            let slot = s6SortedKeys[base + lidx] & 0xFFFFu;
            wgSlotIds[lidx] = slot;
            if (slot < numTriSlots) {
                wgTris[lidx] = s6TriSlots[slot];
            }
        }
        workgroupBarrier(); // Uniform control flow!

        for (var k: u32 = 0u; k < count; k++) {
            let slot = wgSlotIds[k];
            if (slot < numTriSlots) {
                let ts = wgTris[k];
                let e12v = eval_edge_pinned_2x2(ts.e0.xyz, xc, yc);
                let e20v = eval_edge_pinned_2x2(ts.e1.xyz, xc, yc);
                let e01v = eval_edge_pinned_2x2(ts.e2.xyz, xc, yc);
                let e12a = array<f32, 4>(e12v.x, e12v.y, e12v.z, e12v.w);
                let e20a = array<f32, 4>(e20v.x, e20v.y, e20v.z, e20v.w);
                let e01a = array<f32, 4>(e01v.x, e01v.y, e01v.z, e01v.w);
                for (var q: u32 = 0u; q < 4u; q++) {
                    let e12 = e12a[q]; let e20 = e20a[q]; let e01 = e01a[q];
                    if (inside_top_left(e12, ts.e0.x, ts.e0.y)
                        && inside_top_left(e20, ts.e1.x, ts.e1.y)
                        && inside_top_left(e01, ts.e2.x, ts.e2.y)) {
                        let sSum = e12 + e20 + e01;
                        let zi = sSum * ts.e0.w;
                        if (sSum > 0.0 && zi > zInv[q]) {
                            let invS = 1.0 / sSum;
                            let b0 = e12 * invS; let b1 = e20 * invS; let b2 = e01 * invS;
                            zInv[q] = zi;
                            primId[q] = slot;
                            hitPos[q] = b0 * ts.p0.xyz + b1 * ts.p1.xyz + b2 * ts.p2.xyz;
                            hitNrm[q] = ts.nrmRect.xyz;
                        }
                    }
                }
            } else {
                // @RST.CGAPrimitive(2): Local CGA analytic sphere on EXACT same zInv[q] scale!
                let sp = s6SphSlots[slot - numTriSlots];
                for (var q: u32 = 0u; q < 4u; q++) {
                    let res = cga_sphere_ray_hit(sp.cenRad.xyz, sp.cenRad.w, subDirs[q], s6Params.zNear);
                    if (res.x > 0.5 && res.z > zInv[q]) {
                        zInv[q] = res.z;
                        primId[q] = slot;
                        hitPos[q] = res.y * subDirs[q];
                    }
                }
            }
        }
        workgroupBarrier(); // Protect wgTris before next batch overwrite
    }

    // Out-of-bounds guard placed STRICTLY OUTSIDE the uniform tile barrier loop!
    if (px >= s6Params.width || py >= s6Params.height) { return; }

    let gradY = f32(py) / max(1.0, hF);
    // HDR linear studio backdrop calibrated so Reinhard + Gamma yields warm book-paper #f3f0ea -> #e6e2da
    let bgLin = mix(vec3<f32>(8.2, 7.1, 5.2), vec3<f32>(3.8, 3.3, 2.5), gradY);
    var finalSrgb = vec3<f32>(0.0);

    if (s6Params.displayMode == 0u) {
        // Mode 0: 1-Bounce GGX + 2-Level Flat TLAS/BLAS Shadows (MSAA vs SSAA vs 1x1)
        var linCols = array<vec3<f32>, 4>(bgLin, bgLin, bgLin, bgLin);
        if (s6Params.aaMode == 2u) {
            // 1x1 mode (replicate subsample 0)
            if (primId[0] != 0xFFFFFFFFu) {
                let c0 = shade_hit_linear(primId[0], hitPos[0], hitNrm[0], primId[0] >= numTriSlots);
                linCols[0] = c0; linCols[1] = c0; linCols[2] = c0; linCols[3] = c0;
            }
        } else if (s6Params.aaMode == 1u) {
            // Pure 2x2 SSAA: independent BRDF + BVH shadow ray per subsample
            for (var q: u32 = 0u; q < 4u; q++) {
                if (primId[q] != 0xFFFFFFFFu) {
                    linCols[q] = shade_hit_linear(primId[q], hitPos[q], hitNrm[q], primId[q] >= numTriSlots);
                }
            }
        } else {
            // 2x2 MSAA equivalent (60fps default): evaluate ONCE per unique primId (@RST.TileShadeDef(2))
            var cacheId  = array<u32, 4>(0xFFFFFFFFu, 0xFFFFFFFFu, 0xFFFFFFFFu, 0xFFFFFFFFu);
            var cacheCol = array<vec3<f32>, 4>(bgLin, bgLin, bgLin, bgLin);
            var nCache: u32 = 0u;
            for (var q: u32 = 0u; q < 4u; q++) {
                let pid = primId[q];
                if (pid == 0xFFFFFFFFu) { continue; }
                var found = false;
                var col = bgLin;
                for (var c: u32 = 0u; c < nCache; c++) {
                    if (cacheId[c] == pid) { col = cacheCol[c]; found = true; break; }
                }
                if (!found) {
                    col = shade_hit_linear(pid, hitPos[q], hitNrm[q], pid >= numTriSlots);
                    cacheId[nCache] = pid;
                    cacheCol[nCache] = col;
                    nCache += 1u;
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
    } else if (s6Params.displayMode == 1u) {
        // Mode 1: 16x16 Tile Binning Load Heatmap (k_t = rEnd - rStart)
        let kTile = f32(select(0u, rEnd - rStart, rEnd > rStart));
        let heat  = heatmap_ramp(kTile / 24.0);
        var shadeHint = 0.92;
        if (primId[0] != 0xFFFFFFFFu) {
            var nW = hitNrm[0];
            if (primId[0] >= numTriSlots) {
                let sp = s6SphSlots[primId[0] - numTriSlots];
                nW = normalize(unit_motor_apply_dir(s6Scene.camMotor, normalize(hitPos[0] - sp.cenRad.xyz)));
            }
            shadeHint = 0.72 + 0.28 * max(0.0, dot(nW, normalize(vec3<f32>(0.45, 0.80, 0.38))));
        }
        finalSrgb = heat * shadeHint;
        // Crisp 16x16 tile border
        if (lid.x == 0u || lid.y == 0u) {
            finalSrgb = mix(finalSrgb, vec3<f32>(0.18, 0.20, 0.24), 0.34);
        }
    } else if (s6Params.displayMode == 2u) {
        // Mode 2: Shared Reverse-Z Depth (f / z_hit) & Tri x CGA Sphere Seam Contours
        var colAcc = vec3<f32>(0.0);
        for (var q: u32 = 0u; q < 4u; q++) {
            if (primId[q] == 0xFFFFFFFFu) {
                colAcc += vec3<f32>(0.10, 0.12, 0.16);
            } else {
                let zi = zInv[q];
                let dNorm = clamp((zi - 0.16) / 0.72, 0.0, 1.0);
                let cNear = vec3<f32>(0.96, 0.88, 0.66);
                let cMid  = vec3<f32>(0.16, 0.64, 0.62);
                let cFar  = vec3<f32>(0.14, 0.20, 0.42);
                var dc = select(mix(cMid, cNear, (dNorm - 0.5) * 2.0), mix(cFar, cMid, dNorm * 2.0), dNorm < 0.5);
                // Periodic iso-zInv contour rings proving continuous Tri x CGA depth scale!
                let ring = abs(fract(zi * 16.0) - 0.5);
                let contour = select(1.0, 0.72, ring < 0.055);
                // Subtle warm tint on CGA spheres so analytic sphere vs triangle seam pops
                if (primId[q] >= numTriSlots) {
                    dc = mix(dc, vec3<f32>(0.95, 0.58, 0.26), 0.22);
                }
                colAcc += dc * contour;
            }
        }
        finalSrgb = 0.25 * colAcc;
    } else {
        // Mode 3: Shared-Edge Watertightness & Fixed 2-Slot Near-Clip Visualizer
        var colAcc = vec3<f32>(0.0);
        for (var q: u32 = 0u; q < 4u; q++) {
            let pid = primId[q];
            if (pid == 0xFFFFFFFFu) {
                colAcc += vec3<f32>(0.94, 0.92, 0.88);
            } else if (pid >= numTriSlots) {
                let sp = s6SphSlots[pid - numTriSlots];
                let nCam = normalize(hitPos[q] - sp.cenRad.xyz);
                let nW = normalize(unit_motor_apply_dir(s6Scene.camMotor, nCam));
                let lit = 0.42 + 0.58 * max(0.0, dot(nW, normalize(vec3<f32>(0.45, 0.80, 0.38))));
                let mer = abs(fract(nCam.y * 5.0) - 0.5) < 0.06;
                let baseS = vec3<f32>(0.12, 0.64, 0.56) * lit;
                colAcc += select(baseS, vec3<f32>(0.96, 0.84, 0.42), mer);
            } else {
                let ts = s6TriSlots[pid];
                let slotMeta = bitcast<u32>(ts.e1.w);
                let subSlot = slotMeta & 1u;
                let srcTri  = (slotMeta >> 1u) & 0x7FFFu;
                let lit = 0.58 + 0.42 * max(0.0, dot(normalize(hitNrm[q]), normalize(vec3<f32>(0.45, 0.80, 0.38))));
                // Highlight Slot-1 triangles emitted by 4-vertex near-clip quad splitting in vivid coral!
                let baseT = select(pastel_hash_color(srcTri + 17u), vec3<f32>(0.92, 0.28, 0.20), subSlot == 1u);
                colAcc += baseT * lit;
            }
        }
        finalSrgb = 0.25 * colAcc;
    }

    // Optional 16x16 tile grid overlay on any mode (flag bit 0)
    if ((s6Params.flags & 1u) != 0u && s6Params.displayMode != 1u) {
        if (lid.x == 0u || lid.y == 0u) {
            finalSrgb = mix(finalSrgb, vec3<f32>(0.10, 0.46, 0.42), 0.32);
        }
    }

    s6OutPixels[py * s6Params.width + px] = pack_rgba8(finalSrgb);
}

// ==========================================================================
// Fullscreen Blit Pass (presents compute-rasterized s6OutPixels to canvas)
// ==========================================================================

@group(0) @binding(0) var<uniform> blitParams: FrameParams;
@group(0) @binding(1) var<storage, read> blitPixels: array<u32>;

struct VsOut {
    @builtin(position) pos: vec4<f32>,
};

@vertex
fn vs_fullscreen(@builtin(vertex_index) vid: u32) -> VsOut {
    var p = array<vec2<f32>, 3>(
        vec2<f32>(-1.0, -1.0),
        vec2<f32>( 3.0, -1.0),
        vec2<f32>(-1.0,  3.0)
    );
    var o: VsOut;
    o.pos = vec4<f32>(p[vid], 0.0, 1.0);
    return o;
}

@fragment
fn fs_blit(@builtin(position) fragPos: vec4<f32>) -> @location(0) vec4<f32> {
    let px = min(u32(fragPos.x), blitParams.width - 1u);
    let py = min(u32(fragPos.y), blitParams.height - 1u);
    let packed = blitPixels[py * blitParams.width + px];
    let r = f32(packed & 0xFFu) / 255.0;
    let g = f32((packed >> 8u) & 0xFFu) / 255.0;
    let b = f32((packed >> 16u) & 0xFFu) / 255.0;
    return vec4<f32>(r, g, b, 1.0);
}
