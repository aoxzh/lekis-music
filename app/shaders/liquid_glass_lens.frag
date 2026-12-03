// Liquid glass lens: content under a rounded rectangle magnifies gently in the
// center, bends sharply near the curved bezel, splits RGB wavelengths along the
// rim (chromatic dispersion), and catches directional Fresnel specular light.
//
// Optical rim refraction adapted from Kyant's Backdrop (AndroidLiquidGlass,
// `internal/Shaders.kt`, REFRACTION; Copyright 2025 Kyant, Apache-2.0),
// extended with Flutter Impeller chromatic dispersion, convex magnification,
// and directional Fresnel specular highlights.

#version 460 core
#include <flutter/runtime_effect.glsl>

precision highp float;

// Set by the engine: size of the filter input texture, in pixels.
uniform vec2 uSize;
// The glass shape in texture pixels: left, top, width, height.
uniform vec4 uRect;
uniform float uRadius;
// How far in from the rim the lens reaches, and how far it bends, in pixels.
uniform float uRefractionHeight;
uniform float uRefractionAmount;
// Chromatic dispersion spread in pixels along the bevel.
uniform float uDispersion;
// Directional Fresnel specular highlight strength (0..1).
uniform float uSpecular;

uniform sampler2D uTexture;

out vec4 fragColor;

float sdRoundedRect(vec2 coord, vec2 halfSize, float radius) {
  vec2 cornerCoord = abs(coord) - (halfSize - vec2(radius));
  float outside = length(max(cornerCoord, 0.0)) - radius;
  float inside = min(max(cornerCoord.x, cornerCoord.y), 0.0);
  return outside + inside;
}

vec2 gradSdRoundedRect(vec2 coord, vec2 halfSize, float radius) {
  vec2 cornerCoord = abs(coord) - (halfSize - vec2(radius));
  if (cornerCoord.x >= 0.0 || cornerCoord.y >= 0.0) {
    vec2 clamped = max(cornerCoord, 0.0);
    float len = length(clamped);
    return len > 1e-4 ? sign(coord) * (clamped / len) : vec2(0.0);
  }
  float gradX = step(cornerCoord.y, cornerCoord.x);
  return sign(coord) * vec2(gradX, 1.0 - gradX);
}

float circleMap(float x) {
  float c = clamp(x, 0.0, 1.0);
  return 1.0 - sqrt(max(0.0, 1.0 - c * c));
}

vec4 sampleAt(vec2 p) {
  vec2 uv = clamp(p, vec2(0.5), uSize - vec2(0.5)) / uSize;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uTexture, uv);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 halfSize = uRect.zw * 0.5;
  vec2 center = uRect.xy + halfSize;
  vec2 centered = frag - center;
  float radius = min(uRadius, min(halfSize.x, halfSize.y));
  float sd = sdRoundedRect(centered, halfSize, radius);

  vec4 result;
  if (sd > 0.0) {
    result = sampleAt(frag);
  } else {
    // Subtle convex lens magnification across the clear glass interior (~3.5%).
    vec2 magnified = center + centered * 0.965;
    float depth = -sd;
    float edgeFactor = clamp(1.0 - depth / max(uRefractionHeight, 1.0), 0.0, 1.0);

    if (edgeFactor <= 0.0) {
      result = sampleAt(magnified);
    } else {
      float lens = circleMap(edgeFactor);
      float gradRadius = min(radius * 1.35, min(halfSize.x, halfSize.y));
      vec2 grad = gradSdRoundedRect(centered, halfSize, gradRadius);

      // Bend background pixels inward around the curved glass lip.
      vec2 basePos = magnified + (lens * -uRefractionAmount) * grad;

      // Prism chromatic dispersion: red bends slightly less than blue at the bevel.
      float disp = uDispersion * lens * lens;
      vec4 cR = sampleAt(basePos + grad * disp);
      vec4 cG = sampleAt(basePos);
      vec4 cB = sampleAt(basePos - grad * disp);
      vec4 color = vec4(cR.r, cG.g, cB.b, cG.a);

      // Fresnel edge lift + directional specular glint (top-left key + bottom-right bounce).
      vec2 keyLight = normalize(vec2(-0.72, -0.70));
      float keyDot = max(dot(-grad, keyLight), 0.0);
      float bounceDot = max(dot(-grad, -keyLight), 0.0);
      float rim = pow(edgeFactor, 2.4);
      float specular = rim * (0.22 + 0.78 * pow(keyDot, 2.2) + 0.45 * pow(bounceDot, 2.6)) * uSpecular;

      // Subtle internal caustic depth right behind the bezel lip.
      float innerGlow = pow(edgeFactor, 4.0) * 0.10 * uSpecular;
      color.rgb = clamp(color.rgb + vec3(specular + innerGlow), 0.0, 1.0);
      result = color;
    }
  }
  fragColor = result;
}
