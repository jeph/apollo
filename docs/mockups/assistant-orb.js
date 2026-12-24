const vertex = 'attribute vec2 at; void main() { gl_Position = vec4(at, 0., 1.); }';
const fragment = `
precision highp float;
uniform float side, time, flow, swirl, sway, listening, working, speaking, unread;

float pool(vec2 p, vec2 center, float tightness) {
  vec2 d = p - center;
  return exp(-tightness * dot(d, d));
}
mat2 turn(float a) { return mat2(cos(a), -sin(a), sin(a), cos(a)); }
float melt(float a, float b, float k) {
  float h = clamp(.5 + .5 * (b - a) / k, 0., 1.);
  return mix(b, a, h) - k * h * (1. - h);
}
// Waves around the squared radius average out, so the lumps never change the body's area.
float lumps(float angle, float heard) {
  float still = .075 * sin(angle * 2. + time * .3 + .4) + .055 * sin(angle * 3. - time * .4 + 1.1)
    + .018 * sin(angle * 5. + time * .5);
  float voice = heard * (.12 * sin(angle * 2. + time * 3.1) + .09 * sin(angle * 3. - time * 4.3));
  return sqrt(1. + still * (1. - .6 * heard) + voice);
}

void main() {
  vec2 p = gl_FragCoord.xy / side * 2. - 1.;
  float heard = listening * (.35 + .65 * (.5 + .5 * sin(time * 5.9 + 2. * sin(time * 2.3))));
  float said = speaking * (.65 + .35 * sin(time * 8.3 + 1.9 * sin(time * 3.7)));
  float size = .576 * (1. + .07 * heard + .06 * said - .05 * working);
  float radius = size * lumps(atan(p.y, p.x), heard);
  float d = length(p) - radius;
  vec2 bud = normalize(vec2(1.06, 1.));
  vec2 drop = bud * 1.19 * size * lumps(atan(bud.y, bud.x), heard) * mix(.5, 1., unread)
    + .015 * vec2(sin(time * 1.3), cos(time * 1.7));
  d = mix(d, melt(d, length(p - drop) - .15 * unread, .09), smoothstep(0., .1, unread));

  vec2 q = p / radius;
  float r = length(q);
  q = turn(swirl + (sway + 2.3 * working) * (1.3 - r)) * q;
  vec2 eye = .24 * vec2(sin(flow * 1.1 + 2.), cos(flow));
  vec2 lean = q - eye;
  q = eye + turn(2.6 * exp(-1.3 * dot(lean, lean))) * lean;
  q += .12 * sin(q.yx * vec2(2.2, -2.6) + q * 1.1 + vec2(1.3, -1.7) * flow);
  float drift = .45 * sin(flow * .4);
  float a = pool(q, vec2(drift, .74), 3.4) + pool(q, vec2(-.3, -.76), 4.4);
  float b = pool(q, vec2(.68, -.1), 2.3) + pool(q, vec2(-.74, drift), 3.7);
  vec3 color = mix(vec3(.33, .52, .98), vec3(.72, .49, .97), smoothstep(.24, .74, a));
  color = mix(color, vec3(.99, .71, .88), smoothstep(.4, .82, b));
  color = mix(color, vec3(.25, .17, .58), .55 * smoothstep(.6, .3, b) * smoothstep(1.1, .2, r));
  color += speaking * (.1 + .2 * said) * sin(r * 15. - time * 9.) * smoothstep(1.05, .25, r);
  color = mix(color, color * color, .35 * smoothstep(.2, .85, r) * smoothstep(1.05, .85, r));
  color = mix(color, vec3(.79, .71, 1.), .8 * pow(clamp(r, 0., 1.), 7.));
  color += .75 * smoothstep(.34, 0., length((p / radius - vec2(-.36, .48)) * mat2(.8, .6, -.6, .8) * vec2(.75, 1.5)));
  vec2 bead = (p - drop) / .15;
  vec3 pearl = mix(vec3(.97, .6, .84), vec3(1., .9, .97), smoothstep(.8, -.5, length(bead - vec2(-.3, .35))));
  color = mix(color, pearl, smoothstep(1.35, .85, length(bead)) * unread);

  float pixel = 2.4 / side;
  float body = 1. - smoothstep(-pixel, pixel, d);
  float halo = .42 * (heard + said) * exp(-max(d, 0.) * 13.) * smoothstep(1., .8, length(p));
  float alpha = max(body, halo);
  gl_FragColor = vec4(mix(vec3(.74, .58, .97), clamp(color, 0., 1.), body) * alpha, alpha);
}`;

const moods = {
  resting: { calm: 1, speed: .22, spin: .18 },
  listening: { listening: 1, speed: .45, spin: .37 },
  working: { working: 1, speed: .5, spin: 2.85 },
  speaking: { speaking: 1, speed: .4, spin: .4 },
  unread: { unread: 1, calm: 1, speed: .22, spin: .18 },
};
const turn = 2 * Math.PI;
// The shader multiplies time and flow by tenths only, so all its waves meet again here.
const loop = 10 * turn;
const pause = 8.4;
const slosh = 2.6;
const smooth = x => (1 - Math.cos(Math.min(1, Math.max(0, x)) * Math.PI)) / 2;
function sloshing(time) {
  const cycle = pause + slosh;
  const at = Math.max(0, time % cycle - pause) / slosh;
  const swell = smooth(at / .3) * smooth((1 - at) / .7);
  const side = Math.floor(time / cycle) % 2 ? -1 : 1;
  return { surge: 1.8 * swell, sway: side * .85 * swell * Math.sin(1.5 * turn * at) };
}
const channels = ['listening', 'working', 'speaking', 'unread', 'calm', 'speed', 'spin'];
const glass = document.createElement('canvas');
glass.width = glass.height = 512;
const gl = glass.getContext('webgl', { premultipliedAlpha: true, preserveDrawingBuffer: true });
const program = gl.createProgram();
for (const [type, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
  const shader = gl.createShader(type);
  gl.shaderSource(shader, source);
  gl.compileShader(shader);
  if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(shader));
  gl.attachShader(program, shader);
}
gl.linkProgram(program);
gl.useProgram(program);
gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
gl.enableVertexAttribArray(0);
gl.bindAttribLocation(program, 0, 'at');
gl.linkProgram(program);
gl.useProgram(program);
gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
const uniforms = Object.fromEntries(['side', 'time', 'flow', 'swirl', 'sway', 'listening', 'working', 'speaking', 'unread']
  .map(name => [name, gl.getUniformLocation(program, name)]));
const motion = new WeakMap();

function drawOrbs(time, elapsed) {
  const { surge, sway } = sloshing(time);
  document.querySelectorAll('canvas.orb').forEach(canvas => {
    const target = { listening: 0, working: 0, speaking: 0, unread: 0, calm: 0, ...moods[canvas.dataset.mood] };
    let state = motion.get(canvas);
    if (!state) {
      state = { ...target, flow: 3, swirl: .6 };
      motion.set(canvas, state);
    }
    const ease = 1 - Math.exp(-elapsed * 7);
    channels.forEach(name => { state[name] += (target[name] - state[name]) * ease; });
    const step = elapsed * (1 + surge * state.calm);
    state.flow = (state.flow + state.speed * step) % loop;
    state.swirl = (state.swirl + state.spin * step) % turn;
    const side = Math.min(glass.width, Math.round(canvas.clientWidth * 2));
    if (!side) return;
    if (canvas.width !== side) canvas.width = canvas.height = side;
    gl.viewport(0, 0, side, side);
    gl.uniform1f(uniforms.side, side);
    gl.uniform1f(uniforms.time, time % loop);
    gl.uniform1f(uniforms.sway, sway * state.calm);
    ['flow', 'swirl', 'listening', 'working', 'speaking', 'unread'].forEach(name => gl.uniform1f(uniforms[name], state[name]));
    gl.clear(gl.COLOR_BUFFER_BIT);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    const context = canvas.getContext('2d');
    context.clearRect(0, 0, side, side);
    context.drawImage(glass, 0, glass.height - side, side, side, 0, 0, side, side);
  });
}

const still = matchMedia('(prefers-reduced-motion: reduce)');
let last = 0;
function tick(now) {
  const time = still.matches ? 2 : now / 1000;
  drawOrbs(time, still.matches ? 1 : Math.min(.05, time - last));
  last = time;
  requestAnimationFrame(tick);
}
requestAnimationFrame(tick);
