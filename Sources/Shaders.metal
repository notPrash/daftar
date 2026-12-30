// Everything the graphics chip runs. Light is traced once when the room or the hour changes, then only looked up.
#include <metal_stdlib>
#include <metal_raytracing>
using namespace metal;
using namespace raytracing;

struct Vertex { packed_float3 p; uint n, c; packed_float2 uv; uint m; };
struct Instance { float4 x, y, z; uint4 tint; float4 lamp; }; // lamp: place of a small light next to it, colour in w
struct Frame {
  float4x4 view, back, sunMap;
  float4 eye;                    // w: seconds
  float4 sun, sunColor;          // sun.w is 0 at night
  float4 skyTop, skyLow, ground; // skyTop.w: how bright the stars and city windows are
  float4 low, size;              // the box of light samples in the room
  float4 floorBox;               // x, z, 1 / width, 1 / depth of the floor
  float4 screen;                 // width, height, exposure, haze
  float4 wind;                   // how hard it blows, how hard it rains
};
struct Lamp { packed_float3 a; uint color; packed_float3 b; float power; };
struct Glow { packed_float3 at; float size; float4 color; };

constant bool mirrored [[function_constant(0)]]; // drawing what the polished floor shows
constexpr sampler even(filter::linear, address::clamp_to_edge);
constexpr sampler tiled(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));

static float3 color(uint c) { return pow(unpack_unorm4x8_to_float(c).rgb, 2.2); }
static float3 way(uint n) { return unpack_snorm10a2_to_float(n).xyz; }

static float3 sky(float3 d, constant Frame& f) {
  float3 c = mix(f.skyLow.rgb, f.skyTop.rgb, pow(saturate(d.y), .5));
  c += f.sunColor.rgb * (pow(saturate(dot(d, f.sun.xyz)), 24) * .05 + pow(saturate(dot(d, f.sun.xyz)), 900) * 2);
  return d.y < 0 ? mix(c, f.ground.rgb, saturate(-d.y * 8)) : c;
}
// Light arriving at a point from all around, seen by a surface that faces n.
static float3 around(texture3d<float> r, texture3d<float> g, texture3d<float> b, float3 p, float3 n, constant Frame& f) {
  float3 u = (p - f.low.xyz) / f.size.xyz; float4 w = float4(n, 1);
  return max(0.0, float3(dot(r.sample(even, u, level(0)), w), dot(g.sample(even, u, level(0)), w), dot(b.sample(even, u, level(0)), w)));
}
static float sunlit(float3 p, float3 n, depth2d<float> map, constant Frame& f) {
  constexpr sampler s(filter::linear, address::clamp_to_edge, compare_func::less_equal);
  float3 q = (f.sunMap * float4(p + n * .03, 1)).xyz; float2 u = q.xy * float2(.5, -.5) + .5;
  if (any(u < 0) || any(u > 1)) return 1;
  float sum = 0, t = 1.3 / map.get_width();
  for (int k = 0; k < 4; k++) sum += map.sample_compare(s, u + float2(k & 1 ? .8 : -.8, k & 2 ? .8 : -.8) * t, q.z - .0015);
  return sum / 4;
}
static float3 film(float3 c) { // the bright end rolls off like in a photograph
  c = max(0.0, c - .0008);
  return saturate((c * (2.45 * c + .06)) / (c * (2.25 * c + .6) + .15));
}

struct Point {
  float4 at [[position]];
  float3 world; half3 n, paint, light; float2 uv;
  half gloss [[flat]], glow [[flat]]; ushort layer [[flat]];
};
static Point make(Vertex a, float3 world, float3 n, float3 paint, float3 light, constant Frame& f) {
  Point o; o.at = f.view * float4(world, 1); o.world = world; o.n = half3(n); o.paint = half3(paint); o.light = half3(light); o.uv = a.uv;
  o.gloss = half(a.m & 255) / 255; o.glow = half(a.m >> 8 & 255) / 255; o.layer = a.m >> 16 & 255;
  return o;
}
// Leaves and washing move with the wind. Nothing indoors is marked for it.
static float3 blown(Vertex a, constant Frame& f) {
  float3 p = a.p; if (!(a.m >> 28 & 1)) return p;
  float t = f.eye.w, w = a.uv.y * f.wind.x;
  return p + float3(sin(t * 1.6 + p.z * .8 + p.x * .5) + .4 * sin(t * 4.1 + p.y * 3), .3 * sin(t * 2.3 + p.x * 1.7), cos(t * 1.3 + p.x * .9 + p.y)) * w * .11;
}
vertex Point still(uint i [[vertex_id]], device const Vertex* v [[buffer(0)]], constant Frame& f [[buffer(1)]], device const half4* baked [[buffer(2)]]) {
  Vertex a = v[i]; Point q = make(a, blown(a, f), way(a.n), color(a.c), float3(baked[i].rgb), f);
  if (a.m >> 27 & 1) q.glow *= half(f.skyTop.w); // windows and shop boards across the street come on in the evening
  return q;
}
static float3 place(Instance o, float3 p) { float4 q = float4(p, 1); return float3(dot(o.x, q), dot(o.y, q), dot(o.z, q)); }
static float3 aim(Instance o, float3 n) { return normalize(float3(dot(o.x.xyz, n), dot(o.y.xyz, n), dot(o.z.xyz, n))); }
vertex Point moving(uint i [[vertex_id]], uint k [[instance_id]], device const Vertex* v [[buffer(0)]], constant Frame& f [[buffer(1)]], device const Instance* all [[buffer(3)]],
                    texture3d<float> r [[texture(0)]], texture3d<float> g [[texture(1)]], texture3d<float> b [[texture(2)]]) {
  Vertex a = v[i]; Instance o = all[k];
  float3 p = place(o, a.p), n = aim(o, way(a.n)), paint = color(a.c);
  uint slot = a.m >> 24 & 7;
  if (slot) paint *= color(o.tint[slot - 1]);
  float3 light = around(r, g, b, p + n * .06, n, f);
  if (as_type<uint>(o.lamp.w)) { float3 d = o.lamp.xyz - p; float l = length(d); light += color(as_type<uint>(o.lamp.w)) * saturate(dot(n, d / l) * .8 + .2) * .05 / (l * l + .03); }
  Point q = make(a, p, n, paint, light, f);
  if (a.m >> 27 & 1) q.glow *= half(o.tint.w >> 24) / 255; // this one's light can go up and down
  return q;
}

static half4 finish(float3 c, float3 world, constant Frame& f) {
  float far = length(world - f.eye.xyz);
  c = mix(c, (f.skyLow.rgb * .5 + f.ground.rgb * .3) * float3(1.06, 1, .9), 1 - exp(-far * f.screen.w)) * f.screen.z * float3(1.07, 1.005, .905); // old plaster, teak and dust: everything leans to the warm side
  return half4(half3(mirrored ? c : film(c)), 1);
}
fragment half4 solid(Point in [[stage_in]], constant Frame& f [[buffer(1)]], texture3d<float> r [[texture(0)]], texture3d<float> g [[texture(1)]], texture3d<float> b [[texture(2)]],
                     texture2d_array<half> pictures [[texture(3)]], depth2d<float> map [[texture(4)]]) {
  float3 n = normalize(float3(in.n)), v = normalize(f.eye.xyz - in.world), paint = float3(in.paint), light = float3(in.light);
  if (in.layer) paint *= float3(pictures.sample(tiled, in.uv, in.layer - 1).rgb);
  float s = f.sun.w > 0 ? saturate(dot(n, f.sun.xyz)) : 0;
  if (s > 0) s *= sunlit(in.world, n, map, f);
  float3 c = paint * (light + f.sunColor.rgb * s);
  float edge = pow(1 - saturate(dot(n, v)), 5);
  if (in.gloss > .02 && !mirrored) {
    float3 m = reflect(-v, n);
    c += around(r, g, b, in.world + n * .1, m, f) * float(in.gloss) * (.07 + .5 * edge);
    c += f.sunColor.rgb * s * pow(saturate(dot(m, f.sun.xyz)), 20 + 180 * float(in.gloss)) * float(in.gloss);
  }
  c += light * edge * .025; // cloth and skin catch a little light at the edge
  return finish(c + paint * float(in.glow) * 6, in.world, f);
}
fragment half4 stone(Point in [[stage_in]], constant Frame& f [[buffer(1)]], texture2d_array<half> pictures [[texture(3)]], depth2d<float> map [[texture(4)]], texture2d<float> lit [[texture(5)]], texture2d<float> mirror [[texture(6)]]) {
  float3 v = normalize(f.eye.xyz - in.world), n = float3(0, 1, 0);
  float aisle = step(abs(in.world.x), .75) * step(in.world.z, 3.05); // patterned tiles down the middle, plain ones under the desks
  float3 paint = float3(mix(pictures.sample(tiled, in.uv, 0).rgb, pictures.sample(tiled, in.uv, 1).rgb, half(aisle)));
  float3 light = lit.sample(even, (in.world.xz - f.floorBox.xy) * f.floorBox.zw).rgb;
  float s = f.sun.w > 0 ? f.sun.y * sunlit(in.world, n, map, f) : 0;
  float3 c = paint * (light + f.sunColor.rgb * s);
  float2 u = in.at.xy / f.screen.xy, t = 1.6 / float2(mirror.get_width(), mirror.get_height());
  float3 m = mirror.sample(even, u).rgb * .28;
  for (int k = 0; k < 4; k++) { float2 d = float2(k < 2 ? 1 : -1, k % 2 ? 1 : -1) * t; m += (mirror.sample(even, u + d).rgb + mirror.sample(even, u + d * float2(.4, 2.6)).rgb) * .09; }
  float edge = pow(1 - saturate(v.y), 4), worn = .75 + .25 * float(pictures.sample(tiled, in.uv * .37, 2).r);
  return finish(c + m / f.screen.z * (.045 + .55 * edge) * worn, in.world, f);
}

vertex Point glassy(uint i [[vertex_id]], device const Vertex* v [[buffer(0)]], constant Frame& f [[buffer(1)]]) { Vertex a = v[i]; return make(a, a.p, way(a.n), color(a.c), 0, f); }
fragment half4 glass(Point in [[stage_in]], constant Frame& f [[buffer(1)]], texture3d<float> r [[texture(0)]], texture3d<float> g [[texture(1)]], texture3d<float> b [[texture(2)]]) {
  float3 v = normalize(f.eye.xyz - in.world), n = float3(in.n); n = dot(n, v) < 0 ? -n : n;
  float edge = pow(1 - saturate(dot(n, v)), 5);
  float3 c = around(r, g, b, in.world + n * .4, reflect(-v, n), f) * (.03 + .5 * edge) * f.screen.z;
  return half4(half3(film(c)) + half3(in.paint) * .02h, .045 + .3 * edge);
}

// Rain in front of the windows: streaks in three depths, drawn on one flat piece per window.
fragment half4 wet(Point in [[stage_in]], constant Frame& f [[buffer(1)]]) {
  float t = f.eye.w, sum = 0;
  for (int k = 0; k < 3; k++) {
    float size = 1 + k * .8; float2 u = float2(in.uv.x * (26 * size) + in.uv.y * 1.6, in.uv.y * (1.1 * size) + t * (3.4 + k * .9));
    float cell = floor(u.x), h = fract(sin(cell * 91.7 + k * 17.3) * 4375.5), y = fract(u.y + h * 7), x = abs(fract(u.x) - .5);
    sum += smoothstep(.16, .02, x) * smoothstep(.0, .25, y) * smoothstep(.75, .35, y) * step(.45, h) * (1 - k * .22);
  }
  float a = saturate(sum) * f.wind.y * .5; return half4(half3(.78, .82, .86) * half(a * (f.sun.w > 0 ? 1 : .25)), half(a));
}

struct Sky { float4 at [[position]]; float2 u; };
vertex Sky everywhere(uint i [[vertex_id]]) { float2 p = float2(i == 1 ? 3 : -1, i == 2 ? 3 : -1); return { float4(p, 0, 1), p }; }
fragment half4 heaven(Sky in [[stage_in]], constant Frame& f [[buffer(1)]]) {
  float4 q = f.back * float4(in.u, .5, 1); float3 d = normalize(q.xyz / q.w - f.eye.xyz), c = sky(d, f);
  float2 w = d.xz / max(d.y, .06) * .9 + f.eye.w * .004; // slow clouds
  float k = sin(w.x * 1.7 + sin(w.y * 1.3)) + sin(w.y * 2.3 + sin(w.x * 2.1) * 1.4) * .6 + sin(w.x * 5.1 + w.y * 3.7) * .25;
  c = mix(c, c * 1.12 + f.sunColor.rgb * .04, smoothstep(.5, 1.7, k) * saturate(d.y * 5) * .7);
  float3 cell = floor(d * 190); float star = fract(sin(dot(cell, float3(12.9, 78.2, 37.7))) * 43758.5);
  c += step(.9985, star) * f.skyTop.w * saturate(d.y * 3) * .5;
  c *= f.screen.z;
  return half4(half3(mirrored ? c : film(c)), 1);
}

// Soft discs: light around lamps and screens, and the shade under things.
struct Disc { float4 at [[position]]; float2 u; half4 color; };
vertex Disc halo(uint i [[vertex_id]], uint k [[instance_id]], device const Glow* all [[buffer(3)]], constant Frame& f [[buffer(1)]]) {
  Glow g = all[k]; float2 u = float2(i & 1 ? 1 : -1, i & 2 ? 1 : -1);
  float3 z = normalize(f.eye.xyz - float3(g.at)), x = normalize(cross(float3(0, 1, 0), z)), y = cross(z, x);
  return { f.view * float4(float3(g.at) + (x * u.x + y * u.y) * g.size, 1), u, half4(g.color) };
}
vertex Disc shade(uint i [[vertex_id]], uint k [[instance_id]], device const Glow* all [[buffer(3)]], constant Frame& f [[buffer(1)]]) {
  Glow g = all[k]; float2 u = float2(i & 1 ? 1 : -1, i & 2 ? -1 : 1);
  return { f.view * float4(float3(g.at) + float3(u.x, 0, u.y) * g.size, 1), u, half4(g.color) };
}
fragment half4 disc(Disc in [[stage_in]]) { half d = saturate(1 - half(length(in.u))); return half4(in.color.rgb * d * d * in.color.a, 0); }
fragment half4 dark(Disc in [[stage_in]]) { half d = smoothstep(0.h, 1.h, saturate(1 - half(length(in.u)))); return half4(0, 0, 0, d * in.color.a); }

// A line around whoever you point at.
vertex float4 rim(uint i [[vertex_id]], uint k [[instance_id]], device const Vertex* v [[buffer(0)]], constant Frame& f [[buffer(1)]], device const Instance* all [[buffer(3)]]) {
  Vertex a = v[i]; Instance o = all[k]; float3 p = place(o, a.p);
  return f.view * float4(p + aim(o, way(a.n)) * (.006 + .0022 * length(p - f.eye.xyz)), 1);
}
fragment half4 rimColor(constant float4& c [[buffer(0)]]) { return half4(c); }

vertex float4 stillSun(uint i [[vertex_id]], device const Vertex* v [[buffer(0)]], constant Frame& f [[buffer(1)]]) { return f.sunMap * float4(blown(v[i], f), 1); }
vertex float4 movingSun(uint i [[vertex_id]], uint k [[instance_id]], device const Vertex* v [[buffer(0)]], constant Frame& f [[buffer(1)]], device const Instance* all [[buffer(3)]]) { return f.sunMap * float4(place(all[k], v[i].p), 1); }

// ---- Tracing the light ----

struct Job { uint first, lamps, rays, turn; uint4 dims; float4 average[24]; };
#define SCENE primitive_acceleration_structure scene [[buffer(0)]], device const Vertex* v [[buffer(1)]], device const uint* idx [[buffer(2)]], constant Frame& f [[buffer(3)]], constant Job& job [[buffer(4)]], device const Lamp* lamps [[buffer(5)]], \
  texture3d<float> r [[texture(0)]], texture3d<float> g [[texture(1)]], texture3d<float> b [[texture(2)]]
#define PASS scene, v, idx, f, job, lamps, r, g, b
#define TAKE primitive_acceleration_structure scene, device const Vertex* v, device const uint* idx, constant Frame& f, constant Job& job, device const Lamp* lamps, texture3d<float> r, texture3d<float> g, texture3d<float> b

static bool blocked(float3 p, float3 d, float far, primitive_acceleration_structure scene) {
  intersector<triangle_data> t; t.assume_geometry_type(geometry_type::triangle); t.accept_any_intersection(true);
  return t.intersect(ray(p, d, .001, far), scene).type != intersection_type::none;
}
// What comes back along one ray: sky, or a surface with the light it has gathered so far.
static float3 seen(float3 p, float3 d, thread bool& inside, TAKE) {
  intersector<triangle_data> t; t.assume_geometry_type(geometry_type::triangle);
  auto h = t.intersect(ray(p, d, .001, 200), scene);
  if (h.type == intersection_type::none) return sky(d, f);
  Vertex a = v[idx[h.primitive_id * 3]], e = v[idx[h.primitive_id * 3 + 1]], c = v[idx[h.primitive_id * 3 + 2]];
  float3 n = normalize(cross(float3(e.p) - float3(a.p), float3(c.p) - float3(a.p)));
  if (dot(n, d) > 0) { inside = true; return 0; }
  float3 q = p + d * h.distance + n * .02, u = (q - f.low.xyz) / f.size.xyz;
  float3 light = any(u < 0) || any(u > 1) ? (f.skyTop.rgb + f.skyLow.rgb) * .3 : around(r, g, b, q, n, f);
  if (f.sun.w > 0 && dot(n, f.sun.xyz) > 0 && !blocked(q, f.sun.xyz, 200, scene)) light += f.sunColor.rgb * dot(n, f.sun.xyz);
  return color(a.c) * job.average[a.m >> 16 & 255].rgb * light;
}
static float3 spread(uint i, uint n, float turn) { // evenly over a ball
  float y = 1 - 2 * (float(i) + .5) / float(n), a = float(i) * 2.399963 + turn, q = sqrt(max(0.0, 1 - y * y));
  return float3(cos(a) * q, y, sin(a) * q);
}
static float3 fromLamps(float3 p, float3 n, bool outside, TAKE) {
  float3 sum = 0;
  for (uint i = 0; i < job.lamps; i++) {
    Lamp l = lamps[i]; float3 mid = (float3(l.a) + float3(l.b)) * .5 - p;
    if (dot(mid, mid) > 90) continue;
    float part = 0; int looks = outside ? 1 : dot(mid, mid) < 8 ? 5 : 2; // soft edges only matter close to a tube
    for (int k = 0; k < looks; k++) {
      float3 d = mix(float3(l.a), float3(l.b), (float(k) + .5) / looks) - p; float s = dot(d, d), far = sqrt(s); d /= far;
      float c = dot(n, d); if (c <= 0) continue;
      if (!blocked(p, d, far - .08, scene)) part += c * (.2 + .8 * saturate(d.y)) / (s + .3); // a tube has a white tin back, so little goes up
    }
    sum += color(l.color) * l.power * part / looks;
  }
  return sum;
}
static float3 gather(float3 p, float3 n, float turn, uint rays, bool outside, TAKE) {
  float3 sum = 0; bool inside = false;
  for (uint i = 0; i < rays; i++) { float3 d = normalize(spread(i, rays, turn) + n * 1.001); sum += seen(p, d, inside, PASS); }
  return sum / float(rays) + fromLamps(p, n, outside, PASS);
}

kernel void bakeAir(uint3 here [[thread_position_in_grid]], SCENE, texture3d<float, access::write> R [[texture(3)]], texture3d<float, access::write> G [[texture(4)]], texture3d<float, access::write> B [[texture(5)]]) {
  uint3 at = here + uint3(0, 0, job.first); float3 p = f.low.xyz + (float3(at) + .5) / float3(job.dims.xyz) * f.size.xyz, flatSum = 0, x = 0, y = 0, z = 0; uint dead = 0;
  for (uint i = 0; i < job.rays; i++) {
    bool inside = false; float3 d = spread(i, job.rays, float(job.turn) * .7), l = seen(p, d, inside, PASS);
    if (inside) dead++; else { flatSum += l; x += l * d.x; y += l * d.y; z += l * d.z; }
  }
  float k = 1 / max(1.0, float(job.rays - dead)); flatSum *= k; x *= 2 * k; y *= 2 * k; z *= 2 * k;
  for (uint i = 0; i < job.lamps; i++) {
    Lamp l = lamps[i];
    for (int j = 0; j < 3; j++) {
      float3 d = mix(float3(l.a), float3(l.b), (float(j) + .5) / 3) - p; float s = dot(d, d), far = sqrt(s); if (s > 90) break; d /= far;
      if (blocked(p, d, far - .08, scene)) continue;
      float3 e = color(l.color) * l.power * (.2 + .8 * saturate(d.y)) / (s + .1) / 3;
      flatSum += e * .25; x += e * .5 * d.x; y += e * .5 * d.y; z += e * .5 * d.z;
    }
  }
  float ok = dead * 4 > job.rays ? 0 : 1; // inside a wall or a cupboard: filled from its neighbours afterwards
  R.write(float4(x.r, y.r, z.r, flatSum.r) * ok - (1 - ok), at); G.write(float4(x.g, y.g, z.g, flatSum.g) * ok, at); B.write(float4(x.b, y.b, z.b, flatSum.b) * ok, at);
}
kernel void fillAir(uint3 at [[thread_position_in_grid]], constant Job& job [[buffer(4)]], texture3d<float> r [[texture(0)]], texture3d<float> g [[texture(1)]], texture3d<float> b [[texture(2)]],
                    texture3d<float, access::write> R [[texture(3)]], texture3d<float, access::write> G [[texture(4)]], texture3d<float, access::write> B [[texture(5)]]) {
  float4 sr = r.read(at), sg = g.read(at), sb = b.read(at);
  if (sr.w < 0) {
    sr = sg = sb = 0; float n = 0;
    for (int z = -1; z <= 1; z++) for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
      int3 q = int3(at) + int3(x, y, z); if (any(q < 0) || any(q >= int3(job.dims.xyz))) continue;
      float4 e = r.read(uint3(q)); if (e.w < 0) continue;
      sr += e; sg += g.read(uint3(q)); sb += b.read(uint3(q)); n++;
    }
    if (n > 0) { sr /= n; sg /= n; sb /= n; }
  }
  R.write(sr, at); G.write(sg, at); B.write(sb, at);
}
kernel void bakeStill(uint k [[thread_position_in_grid]], SCENE, device half4* out [[buffer(6)]]) {
  uint i = job.first + k; Vertex a = v[i]; float3 n = way(a.n);
  float3 p = a.p, high = f.low.xyz + f.size.xyz; bool outside = p.x < f.low.x - .3 || p.x > high.x + .3 || p.z < f.low.z - .3 || p.z > high.z + .3, leaf = a.m >> 28 & 1; // the street is far away and mostly sees the sky
  out[i] = half4(half3(gather(p + n * .012, n, float(i % 7) * .13, leaf ? 8 : outside ? 32 : job.rays, outside, PASS)), 1);
}
kernel void bakeFloor(uint2 k [[thread_position_in_grid]], SCENE, texture2d<float, access::write> out [[texture(3)]]) {
  uint2 at = uint2(k.x, k.y + job.first); float2 u = (float2(at) + .5) / float2(out.get_width(), out.get_height());
  float3 p = float3(f.floorBox.x + u.x / f.floorBox.z, .006, f.floorBox.y + u.y / f.floorBox.w);
  out.write(float4(gather(p, float3(0, 1, 0), float((at.x + at.y * 3) % 5) * .17, job.rays, false, PASS), 1), at);
}
