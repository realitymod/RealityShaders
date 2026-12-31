#line 2 "Undergrowth.fx"

/*
	This shader renders lighting for undergrowth elements such as grass, bushes, and low vegetation. It handles specialized rendering for ground cover with wind animation, lighting, and optimized performance for dense vegetation.
*/

#if _HEADERS_
	#include "RealityGraphics.fxh"
	#include "shared/RealityDepth.fxh"
	#include "shared/RealityDirectXTK.fxh"
	#include "shared/RealityPixel.fxh"
	#include "RaCommon.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/shared/RealityDepth.fxh"
	#include "shaders/shared/RealityDirectXTK.fxh"
	#include "shaders/shared/RealityPixel.fxh"
	#include "shaders/RaCommon.fxh"
#endif

string Category = "Effects\\Lighting";

float4x4 _WorldViewProj : WorldViewProjection;
float4x4 _WorldView : WorldView;
float4 _PosOffsetAndScale : PosOffsetAndScale;
float2 _SinCos : SinCos;
float4 _TerrainTexCoordScaleAndOffset : TerrainTexCoordScaleAndOffset;
float3 _CameraPos : CameraPos;
float4 _FadeAndHeightScaleOffset : FadeAndHeightScaleOffset;
float4 _SwayOffsets[16] : SwayOffset;
float4 _ShadowTexCoordScaleAndOffset : ShadowTexCoordScaleAndOffset;
float4 _SunColor : SunColor;
float4 _GIColor : GIColor;
float4 _PointLightPosAtten[4] : PointLightPosAtten;
float4 _PointLightColor[4] : PointLightColor;
int _AlphaRefValue : AlphaRef;
float _LightingScale : LightingScale;

float4 _Transparency_x8 : TRANSPARENCY_X8;

#define _CUSTOMSHADOWSAMPLER_ s3
#define _CUSTOMSHADOWSAMPLERINDEX_ 3

#define CREATE_SAMPLER(SAMPLER_NAME, TEXTURE) \
	sampler2D SAMPLER_NAME = sampler_state \
	{ \
		Texture = (TEXTURE); \
		MinFilter = LINEAR; \
		MagFilter = LINEAR; \
		MipFilter = LINEAR; \
		AddressU = CLAMP; \
		AddressV = CLAMP; \
	};

texture Tex0 : TEXLAYER0;
CREATE_SAMPLER(SampleColorMap, Tex0)

texture Tex1 : TEXLAYER1;
CREATE_SAMPLER(SampleTerrainColorMap, Tex1)

texture Tex2 : TEXLAYER2;
CREATE_SAMPLER(SampleTerrainLightMap, Tex2)

struct APP2VS
{
	float4 Pos : POSITION;
	float2 Tex0 : TEXCOORD0;
	float4 Packed : COLOR;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float4 Tex0 : TEXCOORD1; // .xy = Tex0; .zw = Tex1;
	float3 ShadowTex : TEXCOORD2; // .xy = ShadowCoords.xy; .z = ShadowCoords.w;
	float3 ScaleAndLightZW : TEXCOORD3; // .x = Scale; .yz = LightZW;
};

struct PS2FB
{
	float4 Color : COLOR0;
	#if PR_LOG_DEPTH
		float Depth : DEPTH;
	#endif
};

float4 GetUndergrowthPos(float4 InputPos, float4 InputPacked)
{
	float3 PosOffset = _PosOffsetAndScale.xyz;
	float PosScale = _PosOffsetAndScale.w;

	float4 UnpackedPos = DECODE_SHORT(InputPos) * PosScale;
	float4 Pos = float4(UnpackedPos.xyz, 1.0);
	Pos.xz += _SwayOffsets[InputPacked.z * 255].xy * InputPacked.y * 3.0;
	Pos.xyz += PosOffset.xyz;

	float ViewDistance = _FadeAndHeightScaleOffset.x;
	float FadeFactor = _FadeAndHeightScaleOffset.y;
	float HeightScale = saturate((ViewDistance - distance(Pos.xyz, _CameraPos.xyz)) * FadeFactor);
	Pos.y = ((UnpackedPos.y * HeightScale) + PosOffset.y) + UnpackedPos.w;

	return Pos;
}

/*
	Computes a per-pixel blend factor in [0, 1] used to lerp between the sampled TerrainColor (0.0) and neutral white 1.0 (1.0), so undergrowth roots match the ground while tips retain their natural foliage color.

	WorldPosY: Interpolated vertical position (LocalPos.y) from the vertex shader.
	BakedScale: Per-vertex baked blend weight (Input.Packed.w) in [0, 1].
	_PosOffsetAndScale.y: Base ground Y offset for the undergrowth patch.
	_PosOffsetAndScale.w: World-space patch scale (height normalization range).
*/
float GetTerrainColorBlend(float WorldPosY, float BakedScale)
{
	// Measure vertical height above the patch base, clamped so vertices below the ground offset still receive full ground blending (0.0).
	float HeightFromGround = max(WorldPosY - _PosOffsetAndScale.y, 0.0);

	// Smoothly curve from 0.0 at ground level to 1.0 at full patch scale. Falls back to 0.0 if the patch scale is zero or negative.
	float HeightFade = (_PosOffsetAndScale.w > 0.0)
		? smoothstep(0.0, _PosOffsetAndScale.w, HeightFromGround)
		: 0.0;

	// Start from the original shader's baked blend (BakedScale * 0.5) at the roots and fade smoothly to 1.0 (no terrain tint) toward the tips.
	return saturate(lerp(BakedScale * 0.5, 1.0, HeightFade));
}

VS2PS VS_Undergrowth(APP2VS Input, uniform bool ShadowMapEnable)
{
	VS2PS Output = (VS2PS)0.0;

	float4 Pos = GetUndergrowthPos(Input.Pos, Input.Packed);
	Output.HPos = mul(Pos, _WorldViewProj);
	Output.Pos = float4(Pos.xyz, Output.HPos.w);

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Tex0.xy = DECODE_SHORT(Input.Tex0);
	Output.Tex0.zw = (Pos.xz * _TerrainTexCoordScaleAndOffset.xy) + _TerrainTexCoordScaleAndOffset.zw;
	float2 LightZW = 0.0;
	Output.ShadowTex = (ShadowMapEnable) ? Ra_GetMeshShadowProjection(Pos, LightZW) : 0.0;

	Output.ScaleAndLightZW = float3(Input.Packed.w, LightZW);

	return Output;
}

PS2FB PS_Undergrowth(VS2PS Input, uniform bool PointLightEnable, uniform int LightCount, uniform bool ShadowMapEnable)
{
	PS2FB Output = (PS2FB)0.0;

	float4 Base = RDirectXTK_SRGBToLinearEst(tex2D(SampleColorMap, Input.Tex0.xy));
	#if defined(_EDITOR_)
		float Alpha = Base.a;
	#else
		float Alpha = saturate(Base.a * (_Transparency_x8.a * 8.0));
	#endif
	RPixel_SetHashedAlphaTest(Input.Tex0.xy, Alpha);

	float4 LocalPos = Input.Pos;
	float FogDistance = Ra_GetFogDistance(LocalPos, float4(_CameraPos, 0.0));
	float3 TerrainSunColor = _SunColor;

	float4 TerrainColor = RDirectXTK_SRGBToLinearEst(tex2D(SampleTerrainColorMap, Input.Tex0.zw));
	float TerrainColorBlend = GetTerrainColorBlend(LocalPos.y, Input.ScaleAndLightZW.x);
	TerrainColor = lerp(TerrainColor, 1.0, TerrainColorBlend);
	float4 TerrainLightMap = tex2D(SampleTerrainLightMap, Input.Tex0.zw);
	float TerrainShadow = (ShadowMapEnable) ? RDepth_GetShadowFactor(SampleShadowMap, Input.ShadowTex, Input.ScaleAndLightZW.yz) : 1.0;

	// If thermals assume gray color
	if (Ra_IsTisActive())
	{
		TerrainColor = 1.0 / 3.0;
	}

	float3 Lights = 0.0;
	float LightVec = 0.0;
	float Attenuation = 0.0;

	if (LightCount > 1)
	{
		for (int i = 0; i < LightCount; i++)
		{
			LightVec = LocalPos.xyz - _PointLightPosAtten[i].xyz;
			Attenuation = RPixel_GetLightAttenuation(LightVec, _PointLightPosAtten[i].w);
			Lights += (Attenuation * _PointLightColor[i]);
		}
	} else if (LightCount == 1)
	{
		LightVec = LocalPos.xyz - _PointLightPosAtten[0].xyz;
		Attenuation = RPixel_GetLightAttenuation(LightVec, _PointLightPosAtten[0].w);
		Lights += (Attenuation * _PointLightColor[0]);
	}
	else
	{
		Lights = 0.0;
	}

	float3 TerrainLight = TerrainLightMap.y * _SunColor * TerrainShadow + Lights;
	TerrainLight = (TerrainLight * 2.0) + (TerrainLightMap.z * _GIColor.rgb);

	float4 OutputColor = 0.0;
	OutputColor.rgb = Base.rgb * TerrainColor.rgb * TerrainLight * 2.0;
	OutputColor.a = Alpha;

	Output.Color = OutputColor;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

// { StreamNo, DataType, Usage, UsageIdx }
// DECLARATION_END => End macro
struct VS2PS_Debug
{
	float4 HPos : POSITION;
	#if PR_DEBUG_POSITION
		float4 DebugPos : TEXCOORD0;
	#elif PR_DEBUG_DEPTH
		float DebugDepth : TEXCOORD0;
	#elif PR_DEBUG_NORMALS
		#if PR_LOG_DEPTH
			float DebugLogDepth : TEXCOORD0;
		#endif
	#elif PR_DEBUG_OVERDRAW
		float2 DebugTex0 : TEXCOORD0;
	#endif
};

VS2PS_Debug VS_Debug(APP2VS Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

	float4 Pos = GetUndergrowthPos(Input.Pos, Input.Packed);
	Output.HPos = mul(Pos, _WorldViewProj);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = Pos.xyz;
		#if PR_LOG_DEPTH
			Output.DebugPos.w = LogDepth;
		#endif
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = LogDepth;
	#elif PR_DEBUG_NORMALS
		#if PR_LOG_DEPTH
			Output.DebugLogDepth = LogDepth;
		#endif
	#elif PR_DEBUG_OVERDRAW
		Output.DebugTex0 = DECODE_SHORT(Input.Tex0);
	#endif

	return Output;
}

PS2FB PS_Debug(VS2PS_Debug Input)
{
	PS2FB Output = (PS2FB)0.0;

	#if PR_DEBUG_POSITION
		Output.Color = float4(Input.DebugPos.xyz, 1.0);
		#if PR_LOG_DEPTH
			Output.Depth = RDepth_ApplyLogarithmicDepth(Input.DebugPos.w);
		#endif
	#elif PR_DEBUG_DEPTH
		float DepthColor = RDepth_ApplyLogarithmicDepth(Input.DebugDepth);
		Output.Color = float4(DepthColor.xxx, 1.0);
		#if PR_LOG_DEPTH
			Output.Depth = DepthColor;
		#endif
	#elif PR_DEBUG_NORMALS
		Output.Color = float4(RGraphics_ConvertSNORMtoUNORM_FLT3(float3(0.0, 0.0, 1.0)), 1.0);
		#if PR_LOG_DEPTH
			Output.Depth = RDepth_ApplyLogarithmicDepth(Input.DebugLogDepth);
		#endif
	#elif PR_DEBUG_OVERDRAW
		float Alpha = saturate(tex2D(SampleColorMap, Input.DebugTex0).a * (_Transparency_x8.a * 8.0));
		RPixel_SetHashedAlphaTest(Input.DebugTex0, Alpha);
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_UNDERGROWTH, Alpha);
	#elif PR_DEBUG_WIREFRAME
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_UNDERGROWTH, 1.0);
	#endif

	return Output;
}

#if PR_DEBUG_MODE
	#if PR_DEBUG_OVERDRAW
		#define PR_UG_RENDERSTATES \
			AlphaTestEnable = TRUE; \
			AlphaRef = PR_ALPHA_REF_UNDERGROWTH; \
			AlphaFunc = GREATER; \
			AlphaBlendEnable = TRUE; \
			SrcBlend = ONE; \
			DestBlend = ONE; \
			ZEnable = TRUE; \
			ZWriteEnable = TRUE;
	#elif PR_DEBUG_WIREFRAME
		#define PR_UG_RENDERSTATES \
			FillMode = WIREFRAME; \
			AlphaBlendEnable = FALSE; \
			ZEnable = TRUE; \
			ZWriteEnable = TRUE;
	#else
		#define PR_UG_RENDERSTATES \
			FillMode = SOLID; \
			AlphaBlendEnable = FALSE; \
			ZEnable = TRUE; \
			ZWriteEnable = TRUE;
	#endif
#else
	#define PR_UG_RENDERSTATES \
		FillMode = SOLID; \
		AlphaTestEnable = TRUE; \
		AlphaRef = PR_ALPHA_REF_UNDERGROWTH; \
		AlphaFunc = GREATER; \
		AlphaBlendEnable = FALSE; \
		ZEnable = TRUE; \
		ZWriteEnable = TRUE;
#endif

#define CREATE_TECHNIQUE_UG(TECHNIQUE_NAME, VERTEX_SHADER, PIXEL_SHADER) \
	technique TECHNIQUE_NAME \
	< \
		int Declaration[] = \
		{ \
			{ 0, D3DDECLTYPE_SHORT4, D3DDECLUSAGE_POSITION, 0 }, \
			{ 0, D3DDECLTYPE_SHORT2, D3DDECLUSAGE_TEXCOORD, 0 }, \
			{ 0, D3DDECLTYPE_D3DCOLOR, D3DDECLUSAGE_COLOR, 0 }, \
			DECLARATION_END \
		}; \
	> \
	{ \
		pass Normal \
		{ \
			CullMode = CW; \
			ZFunc = PR_ZFUNC_NOEQUAL; \
			PR_UG_RENDERSTATES \
			VertexShader = compile vs_3_0 VERTEX_SHADER; \
			PixelShader = compile ps_3_0 PIXEL_SHADER; \
		} \
	}

#if PR_DEBUG_MODE
	CREATE_TECHNIQUE_UG(t0_l0, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG(t0_l1, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG(t0_l2, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG(t0_l3, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG(t0_l4, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG(t0_l0_ds, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG(t0_l1_ds, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG(t0_l2_ds, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG(t0_l3_ds, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG(t0_l4_ds, VS_Debug(), PS_Debug())
#else
	CREATE_TECHNIQUE_UG(t0_l0, VS_Undergrowth(false), PS_Undergrowth(false, 0, false))
	CREATE_TECHNIQUE_UG(t0_l1, VS_Undergrowth(false), PS_Undergrowth(true, 1, false))
	CREATE_TECHNIQUE_UG(t0_l2, VS_Undergrowth(false), PS_Undergrowth(true, 2, false))
	CREATE_TECHNIQUE_UG(t0_l3, VS_Undergrowth(false), PS_Undergrowth(true, 3, false))
	CREATE_TECHNIQUE_UG(t0_l4, VS_Undergrowth(false), PS_Undergrowth(true, 4, false))
	CREATE_TECHNIQUE_UG(t0_l0_ds, VS_Undergrowth(true), PS_Undergrowth(false, 0, true))
	CREATE_TECHNIQUE_UG(t0_l1_ds, VS_Undergrowth(true), PS_Undergrowth(false, 1, true))
	CREATE_TECHNIQUE_UG(t0_l2_ds, VS_Undergrowth(true), PS_Undergrowth(false, 2, true))
	CREATE_TECHNIQUE_UG(t0_l3_ds, VS_Undergrowth(true), PS_Undergrowth(false, 3, true))
	CREATE_TECHNIQUE_UG(t0_l4_ds, VS_Undergrowth(true), PS_Undergrowth(false, 4, true))
#endif

/*
	Undergrowth simple shaders
*/

struct APP2VS_Simple
{
	float4 Pos : POSITION;
	float2 Tex0 : TEXCOORD0;
	float4 Packed : COLOR;
	float4 TerrainColorMap : COLOR1;
	float4 TerrainLightMap : COLOR2;
};

struct VS2PS_Simple
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float3 Tex0 : TEXCOORD1; // .xy = Tex0; .z = Scale;
	float3 ShadowTex : TEXCOORD2; // .xy = ShadowCoords.xy; .z = ShadowCoords.w;
	float4 TerrainLightMap : TEXCOORD3;
	float4 TerrainColorMap : TEXCOORD4;
	float2 LightZW : TEXCOORD5;
};

VS2PS_Simple VS_Undergrowth_Simple(APP2VS_Simple Input, uniform bool ShadowMapEnable)
{
	VS2PS_Simple Output = (VS2PS_Simple)0.0;

	float4 Pos = GetUndergrowthPos(Input.Pos, Input.Packed);
	Output.HPos = mul(Pos, _WorldViewProj);
	Output.Pos = float4(Pos.xyz, Output.HPos.w);

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Tex0.xy = DECODE_SHORT(Input.Tex0);
	Output.Tex0.z = Input.Packed.w;
	float2 LightZW = 0.0;
	Output.ShadowTex = (ShadowMapEnable) ? Ra_GetMeshShadowProjection(Pos, LightZW) : 0.0;
	Output.LightZW = LightZW;

	Output.TerrainColorMap = saturate(Input.TerrainColorMap);
	Output.TerrainLightMap = saturate(Input.TerrainLightMap);

	return Output;
}

PS2FB PS_Undergrowth_Simple(VS2PS_Simple Input, uniform bool PointLightEnable, uniform int LightCount, uniform bool ShadowMapEnable)
{
	PS2FB Output = (PS2FB)0.0;

	float4 Base = RDirectXTK_SRGBToLinearEst(tex2D(SampleColorMap, Input.Tex0.xy));
	#if defined(_EDITOR_)
		float Alpha = Base.a;
	#else
		float Alpha = saturate(Base.a * (_Transparency_x8.a * 8.0));
	#endif
	RPixel_SetHashedAlphaTest(Input.Tex0.xy, Alpha);

	float4 LocalPos = Input.Pos;
	float FogDistance = Ra_GetFogDistance(LocalPos, float4(_CameraPos, 0.0));
	float3 TerrainColor = RDirectXTK_SRGBToLinearEst(Input.TerrainColorMap);
	float TerrainColorBlend = GetTerrainColorBlend(LocalPos.y, Input.Tex0.z);
	TerrainColor = lerp(TerrainColor, 1.0, TerrainColorBlend);

	float3 TerrainLightMap = Input.TerrainLightMap;
	float TerrainShadow = (ShadowMapEnable) ? RDepth_GetShadowFactor(SampleShadowMap, Input.ShadowTex, Input.LightZW) : 1.0;

	// If thermals assume gray color
	if (Ra_IsTisActive())
	{
		TerrainColor = 1.0 / 3.0;
	}

	float3 Lights = 0.0;
	float LightVec = 0.0;
	float Attenuation = 0.0;

	if (LightCount > 1)
	{
		for (int i = 0; i < LightCount; i++)
		{
			LightVec = LocalPos.xyz - _PointLightPosAtten[i].xyz;
			Attenuation = RPixel_GetLightAttenuation(LightVec, _PointLightPosAtten[i].w);
			Lights += (Attenuation * _PointLightColor[i]);
		}
	} else if (LightCount == 1)
	{
		LightVec = LocalPos.xyz - _PointLightPosAtten[0].xyz;
		Attenuation = RPixel_GetLightAttenuation(LightVec, _PointLightPosAtten[0].w);
		Lights += (Attenuation * _PointLightColor[0]);
	}

	else
	{
		Lights = 0.0;
	}


	float3 TerrainLight = TerrainLightMap.y * _SunColor * TerrainShadow + Lights;
	TerrainLight = (TerrainLight * 2.0) + (TerrainLightMap.z * _GIColor.rgb);

	float4 OutputColor = 0.0;
	OutputColor.rgb = Base.rgb * TerrainColor.rgb * TerrainLight * 2.0;
	OutputColor.a = Alpha;

	Output.Color = OutputColor;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

// { StreamNo, DataType, Usage, UsageIdx }
// DECLARATION_END => End macro
#define CREATE_TECHNIQUE_UG_SIMPLE(TECHNIQUE_NAME, VERTEX_SHADER, PIXEL_SHADER) \
	technique TECHNIQUE_NAME \
	< \
		int Declaration[] = \
		{ \
			{ 0, D3DDECLTYPE_SHORT4, D3DDECLUSAGE_POSITION, 0 }, \
			{ 0, D3DDECLTYPE_SHORT2, D3DDECLUSAGE_TEXCOORD, 0 }, \
			{ 0, D3DDECLTYPE_D3DCOLOR, D3DDECLUSAGE_COLOR, 0 }, \
			{ 0, D3DDECLTYPE_D3DCOLOR, D3DDECLUSAGE_COLOR, 1 }, \
			{ 0, D3DDECLTYPE_D3DCOLOR, D3DDECLUSAGE_COLOR, 2 }, \
			DECLARATION_END \
		}; \
	> \
	{ \
		pass Normal \
		{ \
			CullMode = CW; \
			ZFunc = PR_ZFUNC_NOEQUAL; \
			PR_UG_RENDERSTATES \
			VertexShader = compile vs_3_0 VERTEX_SHADER; \
			PixelShader = compile ps_3_0 PIXEL_SHADER; \
		} \
	}

#if PR_DEBUG_MODE
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l0_simple, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l1_simple, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l2_simple, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l3_simple, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l4_simple, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l0_ds_simple, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l1_ds_simple, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l2_ds_simple, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l3_ds_simple, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l4_ds_simple, VS_Debug(), PS_Debug())
#else
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l0_simple, VS_Undergrowth_Simple(false), PS_Undergrowth_Simple(false, 0, false))
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l1_simple, VS_Undergrowth_Simple(false), PS_Undergrowth_Simple(true, 1, false))
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l2_simple, VS_Undergrowth_Simple(false), PS_Undergrowth_Simple(true, 2, false))
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l3_simple, VS_Undergrowth_Simple(false), PS_Undergrowth_Simple(true, 3, false))
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l4_simple, VS_Undergrowth_Simple(false), PS_Undergrowth_Simple(true, 4, false))
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l0_ds_simple, VS_Undergrowth_Simple(true), PS_Undergrowth_Simple(false, 0, true))
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l1_ds_simple, VS_Undergrowth_Simple(true), PS_Undergrowth_Simple(true, 1, true))
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l2_ds_simple, VS_Undergrowth_Simple(true), PS_Undergrowth_Simple(true, 2, true))
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l3_ds_simple, VS_Undergrowth_Simple(true), PS_Undergrowth_Simple(true, 3, true))
	CREATE_TECHNIQUE_UG_SIMPLE(t0_l4_ds_simple, VS_Undergrowth_Simple(true), PS_Undergrowth_Simple(true, 4, true))
#endif

/*
	Undergrowth ZOnly shaders
*/

struct VS2PS_ZOnly
{
	float4 HPos : POSITION;
	float3 Tex0 : TEXCOORD0;
};

VS2PS_ZOnly VS_Undergrowth_ZOnly(APP2VS Input)
{
	VS2PS_ZOnly Output = (VS2PS_ZOnly)0.0;

	float4 Pos = GetUndergrowthPos(Input.Pos, Input.Packed);
	Output.HPos = mul(Pos, _WorldViewProj);
	Output.Tex0.xy = DECODE_SHORT(Input.Tex0);

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Tex0.z = Output.HPos.w + 1.0;
	#endif

	return Output;
}

PS2FB PS_Undergrowth_ZOnly(VS2PS_ZOnly Input)
{
	PS2FB Output = (PS2FB)0.0;

	float4 OutputColor = tex2D(SampleColorMap, Input.Tex0.xy);
	OutputColor.a = saturate(OutputColor.a * (_Transparency_x8.a * 8.0));
	RPixel_SetHashedAlphaTest(Input.Tex0.xy, OutputColor.a);

	Output.Color = OutputColor;

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Tex0.z);
	#endif

	return Output;
}

// { StreamNo, DataType, Usage, UsageIdx }
// DECLARATION_END => End macro
#define CREATE_TECHNIQUE_UG_ZONLY(TECHNIQUE_NAME, VERTEX_SHADER, PIXEL_SHADER) \
	technique TECHNIQUE_NAME \
	< \
		int Declaration[] = \
		{ \
			{ 0, D3DDECLTYPE_SHORT4, D3DDECLUSAGE_POSITION, 0 }, \
			{ 0, D3DDECLTYPE_SHORT2, D3DDECLUSAGE_TEXCOORD, 0 }, \
			{ 0, D3DDECLTYPE_D3DCOLOR, D3DDECLUSAGE_COLOR, 0 }, \
			DECLARATION_END \
		}; \
	> \
	{ \
		pass Normal \
		{ \
			CullMode = CW; \
			ZFunc = PR_ZFUNC_NOEQUAL; \
			ColorWriteEnable = 0; \
			PR_UG_RENDERSTATES \
			VertexShader = compile vs_3_0 VERTEX_SHADER; \
			PixelShader = compile ps_3_0 PIXEL_SHADER; \
		} \
	}

#if PR_DEBUG_MODE
	CREATE_TECHNIQUE_UG_ZONLY(ZOnly, VS_Debug(), PS_Debug())
	CREATE_TECHNIQUE_UG_ZONLY(ZOnly_Simple, VS_Debug(), PS_Debug())
#else
	CREATE_TECHNIQUE_UG_ZONLY(ZOnly, VS_Undergrowth_ZOnly(), PS_Undergrowth_ZOnly())
	CREATE_TECHNIQUE_UG_ZONLY(ZOnly_Simple, VS_Undergrowth_ZOnly(), PS_Undergrowth_ZOnly())
#endif
