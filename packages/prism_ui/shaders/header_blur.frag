#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec2 uAxis;
uniform float uHeight;
uniform sampler2D uSource;
out vec4 fragColor;

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 uv = p / uSize;
  float y = p.y / min(uHeight, uSize.y);
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  float sigma = length(uAxis) * (1.0 - smoothstep(0.12, 1.0, y));
  if (sigma < 0.25) {
    fragColor = texture(uSource, uv);
    return;
  }
  // Pair adjacent Gaussian taps into a single bilinear sample. Changing
  // sigma rather than spacing keeps fine text from repeating at large radii.
  vec2 stepUV = normalize(uAxis) / uSize;
  vec2 edge = 1.5 / uSize;
  vec4 sum = texture(uSource, uv);
  float weight = 1.0;
  float ratio = exp(-0.5 / (sigma * sigma));
  float decay = ratio * ratio;
  float tap = 1.0;
  for (int i = 1; i <= 20; i += 2) {
    float first = tap * ratio;
    if (first < 0.001) break;
    ratio *= decay;
    tap = first * ratio;
    ratio *= decay;
    float w = first + tap;
    vec2 delta = stepUV * (float(i) + tap / w);
    sum += w * (texture(uSource, clamp(uv - delta, edge, 1.0 - edge)) +
                texture(uSource, clamp(uv + delta, edge, 1.0 - edge)));
    weight += 2.0 * w;
  }
  fragColor = sum / weight;
}
