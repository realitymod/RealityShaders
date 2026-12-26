#line 2 "RaCommon.fxh"

/*
	This header file provides common functions and definitions used across Reality shaders. It includes shared utilities, mathematical operations, and fundamental shader components that form the foundation of the rendering system.
*/

#if _HEADERS_
	#include "RaDefines.fx"
	#include "RealityGraphics.fxh"
	#include "shared/RealityDepth.fxh"
	#include "shared/RealityDirectXTK.fxh"
#else
	#include "shaders/RaDefines.fx"
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/shared/RealityDepth.fxh"
	#include "shaders/shared/RealityDirectXTK.fxh"
#endif

#if _HEADERS_
	#define _HEADERS_
#endif

#if !defined(RACOMMON_FXH)
	#define RACOMMON_FXH

	/*
		Cached shader variables
	*/

	/*
		The Light struct stores the properties of the sun and/or point light
		RaShaderBM: World-Space
		RaShaderSM: Object-Space
		RaShaderSTM: Object-Space
	*/
	#if defined(_EDITOR_)
		struct Light
		{
			float3 pos;
			float3 dir;
			float3 color;
			float attenuation;
		};
	#else
		struct Light
		{
			float3 pos;
			float3 dir;
			float4 color;
			float4 specularColor;
			float attenuation;
		};
	#endif

	bool alphaBlendEnable = true;
	int srcBlend = 5;
	int destBlend = 6;

	bool AlphaTest = false;
	int alphaRef = 20;
	int CullMode = 3; // D3DCULL_CCW

	float GlobalTime;
	float WindSpeed = 0;

	float4 HemiMapConstants;
	float4 Transparency = 1.0;

	float4x4 World;
	float4x4 ViewProjection;
	float4x4 WorldViewProjection;

	float4 FogRange : fogRange;
	float4 FogColor : fogColor;

	/*
		Data manipulation
	*/

	// Decodes value from a Short integer to [-1,1]
	// (2 ^ (16 - 1)) - 1 == 32767.0
	#define DECODE_SHORT(SHORT) (SHORT / 32767.0)

	/*
		Shared transformation code
	*/

	float3 Ra_GetWorldPos(float3 ObjectPos)
	{
		return mul(float4(ObjectPos, 1.0), World).xyz;
	}

	float3 Ra_GetWorldNormal(float3 ObjectNormal)
	{
		return normalize(mul(ObjectNormal, (float3x3)World));
	}

	float3 Ra_GetWorldLightPos(float3 ObjectLightPos)
	{
		return mul(float4(ObjectLightPos, 1.0), World).xyz;
	}

	float3 Ra_GetWorldLightDir(float3 ObjectLightDir)
	{
		return mul(ObjectLightDir, (float3x3)World);
	}

	/*
		Shared thermal code
	*/

	bool Ra_IsTisActive()
	{
		#if defined(_EDITOR_)
			return false;
		#else
			return FogColor.r == 0.0;
		#endif
	}

	/*
		Shared fogging and fading functions

		---

		CPU-side fog packing (from .con Renderer commands):

		1. FogColor (Renderer.fogColor R/G/B):

			- Input 0-255 RGB values are normalized to [0, 1] by dividing by 255.0.
			- FogColor.a stores the near-fog baseline visibility in [0, 1].

		2. FogRange (Renderer.fogStartEndAndBase FarStart/FarEnd/NearStart/Base):

			- Distance intervals are converted into linear scale-and-bias constants so the GPU can evaluate both ramps in one MAD

				F = saturate((FogDistance * FogRange.xy) + FogRange.zw)

				// Far Plane Data
				FogRange.x = 1.0 / (FarEnd - FarStart)
				FogRange.z = -FarStart / (FarEnd - FarStart)

				F.x = (FogDistance / (FarEnd - FarStart)) + (-FarStart / (FarEnd - FarStart))
				F.x = (FogDistance - FarStart) / (FarEnd - FarStart)

				// Near Plane data
				FogRange.y = 1.0 / (NearEnd - NearStart)
				FogRange.w = -NearStart / (NearEnd - NearStart)

				F.y = (FogDistance / (NearEnd - NearStart)) + (-NearStart / (NearEnd - NearStart))
				F.y = (FogDistance - NearStart) / (NearEnd - NearStart)

			- When a ramp is disabled (e.g. Near = -1.0), its scale/bias evaluates out of range or zero and is clamped to [0, 1] by saturate().
	*/

	/*
		Unpacks FogRange into world-space distances:
		.x = FarStart, .y = FarEnd, .z = NearStart, .w = NearEnd
	*/
	float4 Ra_GetUnpackedFogRange()
	{
		bool2 HasScale = (FogRange.xy != 0.0);
		float2 SafeScale = HasScale ? FogRange.xy : 1.0;

		float2 Start = HasScale ? -FogRange.zw / SafeScale : 0.0;
		float2 End = HasScale ? (1.0 - FogRange.zw) / SafeScale : 0.0;

		return float4(Start.x, End.x, Start.y, End.y);
	}

	float Ra_GetFogDistance(float4 ObjectPos, float4 CameraPos)
	{
		return distance(ObjectPos.xyz, CameraPos.xyz);
	}

	float Ra_GetFogValue(float FogDistance)
	{
		// FarNear: .x = Far; .y = Near
		float2 FarNear = (FogDistance * FogRange.xy) + FogRange.zw;

		// FogColor.a is the fog's baseline near plane
		float Far = max(FarNear.x, 0.0);
		float Near = max(FarNear.y, FogColor.a);
		float Delta = Near - Far;

		return saturate(smoothstep(0.1, 0.9, Delta));
	}

	float Ra_GetTileMorphValue(float FogDistance)
	{
		float FarWeight = FogRange.x + FogRange.z;
		return saturate(FogDistance * abs(FarWeight));
	}

	void Ra_ApplyFog(inout float3 Color, in float FogValue)
	{
		float3 Fog = FogColor.rgb;

		// Adjust fog for thermals same way as the sky in SkyDome
		if (Ra_IsTisActive())
		{
			// TIS uses Green + Red channel to determine heat
			Fog.r = 0.0;
			// Green = 1 means cold, Green = 0 hot. Invert channel so clouds (high green) become hot
			// Add constant to make everything colder
			Fog.g = (1.0 - Fog.g) + 0.5;
		}

		Color = lerp(Fog, Color, FogValue);
	}

	float Ra_GetRoadZFade(float3 ObjectPos, float3 CameraPos, float2 FadeValues)
	{
		float FadeDistance = distance(ObjectPos.xyz, CameraPos.xyz);
		return saturate(1.0 - saturate((FadeDistance * FadeValues.x) - FadeValues.y));
	}

	/*
		Shared shadowing functions
	*/

	// Common dynamic shadow stuff
	float4x4 ShadowProjMat : ShadowProjMatrix;
	float4x4 ShadowOccProjMat : ShadowOccProjMatrix;
	float4x4 ShadowTrapMat : ShadowTrapMatrix;

	#if NVIDIA
		#define PR_SHADOW_FILTER LINEAR
	#else
		#define PR_SHADOW_FILTER LINEAR
	#endif

	#if PR_IS_REVERSED_Z
		#define PR_SHADOW_BORDER_COLOR 0x00000000
	#else
		#define PR_SHADOW_BORDER_COLOR 0xFFFFFFFF
	#endif

	#define CREATE_SHADOW_SAMPLER(SAMPLER_NAME, TEXTURE) \
		sampler SAMPLER_NAME = sampler_state \
		{ \
			Texture = (TEXTURE); \
			MinFilter = PR_SHADOW_FILTER; \
			MagFilter = PR_SHADOW_FILTER; \
			MipFilter = PR_SHADOW_FILTER; \
			AddressU = BORDER; \
			AddressV = BORDER; \
			AddressW = BORDER; \
			BorderColor = PR_SHADOW_BORDER_COLOR; \
		}; \

	texture ShadowMap : SHADOWMAP;
	#if defined(_CUSTOMSHADOWSAMPLER_)
		CREATE_SHADOW_SAMPLER(SampleShadowMap : register(_CUSTOMSHADOWSAMPLER_), ShadowMap)
	#else
		CREATE_SHADOW_SAMPLER(SampleShadowMap, ShadowMap)
	#endif

	texture ShadowOccluderMap : SHADOWOCCLUDERMAP;
	CREATE_SHADOW_SAMPLER(SampleShadowOccluderMap, ShadowOccluderMap)

	// Transforms the vertex position from World/Object space to trapezoidal shadow space (xyw) and outputs LightZW
	// tl: Make sure Pos and matrices are in same space!
	float3 Ra_GetMeshShadowProjection(float4 Pos, out float2 LightZW, uniform bool IsOccluder = false)
	{
		float4 ShadowCoords = RDepth_GetMeshShadowProjection(Pos, ShadowTrapMat, (IsOccluder) ? ShadowOccProjMat : ShadowProjMat, LightZW);
		return ShadowCoords.xyw;
	}

	float4 Ra_SetPackedAccumulatedLight(float4 LightMap, float3 GIColor, float3 PointColor)
	{
		float4 PackedAccumulatedLight = 0.0;
		PackedAccumulatedLight.rgb += (GIColor * LightMap.b);
		#if defined(PR_TERRAIN_POINTLIGHT)
			PackedAccumulatedLight.rgb += ((PointColor * LightMap.r) * 0.5);
			PackedAccumulatedLight.rgb = saturate(PackedAccumulatedLight.rgb / 1.5);
		#endif
		PackedAccumulatedLight.a = LightMap.g;
		RDirectXTK_LinearToSRGBEst(PackedAccumulatedLight);

		return PackedAccumulatedLight;
	}

	float4 Ra_GetUnpackedAccumulatedLight(float4 LightMap, float3 SunColor)
	{
		float4 AccumulatedLight = RDirectXTK_SRGBToLinearEst(LightMap);
		#if defined(PR_TERRAIN_POINTLIGHT)
			AccumulatedLight.rgb *= 1.5;
		#endif
		AccumulatedLight.rgb = (AccumulatedLight.rgb * 2.0);
		AccumulatedLight.rgb += (SunColor * (AccumulatedLight.a * 4.0));
		return AccumulatedLight;
	}

	float4 Ra_GetTerrainLight(float4 LightMap, float4 SunColor, float4 GIColor, float4 StaticPointColor)
	{
		float4 TerrainLight = 0.0;
		#if defined(PR_TERRAIN_POINTLIGHT)
			TerrainLight += (LightMap.r * StaticPointColor);
		#endif
		TerrainLight += (GIColor * (LightMap.b * 2.0));
		TerrainLight += (SunColor * (LightMap.g * 4.0));
		return TerrainLight;
	}

#endif
