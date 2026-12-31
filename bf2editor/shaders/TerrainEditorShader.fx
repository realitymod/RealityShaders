#line 2 "TerrainEditorShader.fx"

/*
	This shader provides comprehensive terrain rendering for the editor environment. It handles various terrain visualization modes including detail texturing, grid display, lightmap generation, and specialized editor-specific features like height visualization and material mapping.
*/

#if _HEADERS_
	#include "RealityGraphics.fxh"
	#include "shared/RealityDirectXTK.fxh"
	#include "shared/RealityDepth.fxh"
	#include "shared/RealityPixel.fxh"
	#include "CommonPixelLight.fxh"
	#include "RaCommon.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/shared/RealityDirectXTK.fxh"
	#include "shaders/shared/RealityDepth.fxh"
	#include "shaders/shared/RealityPixel.fxh"
	#include "shaders/CommonPixelLight.fxh"
	#include "shaders/RaCommon.fxh"
#endif

#define POINT_WATER_BIAS 2

float4x4 _ViewProj: matVIEWPROJ;
float4 _ScaleTransXZ : SCALETRANSXZ;
float4 _ScaleTransY : SCALETRANSY;
float4x4 _SETTransXZ : SETTRANSXZ;

float4 _SunColor : SUNCOLOR;
float4 _GIColor : GICOLOR;
float4 _PointColor: POINTCOLOR;
float _DetailFadeMod : DETAILFADEMOD;
float4 _TexOffset : TEXOFFSET;
float2 _SETBiFixTex : SETBIFIXTEX;
float2 _SETBiFixTex2 : SETBIFIXTEX2;
float2 _BiFixTex : BIFIXTEX;

float3 _BlendMod : BLENDMOD = float3(0.0, 0.0, 0.0);
float _WaterHeight : WaterHeight;
float4 _TerrainWaterColor : TerrainWaterColor;

// #define WaterLevel 22.5
// #define _PointColor float4(1.0, 0.5, 0.5, 1.0)

float4 _CameraPos : CAMERAPOS;
float3 _ComponentSelector : COMPONENTSELECTOR;
float2 _NearFarMorphLimits : NEARFARMORPHLIMITS;

float4 _TexScale : TEXSCALE;
float4 _NearTexTiling : NEARTEXTILING;
float4 _FarTexTiling : FARTEXTILING;

float _RefractionIndexRatio = 0.15;
static float R0 = pow(1.0 - _RefractionIndexRatio, 2.0) / pow(1.0 + _RefractionIndexRatio, 2.0);

texture Tex0 : TEXLAYER0;
texture Tex1 : TEXLAYER1;
texture Tex2 : TEXLAYER2;
texture Tex3 : TEXLAYER3;
texture Tex4 : TEXLAYER4;
texture Tex5 : TEXLAYER5;
texture Tex6 : TEXLAYER6;
texture Tex7 : TEXLAYER7;

#define CREATE_SAMPLER(SAMPLER_TYPE, SAMPLER_NAME, TEXTURE, MIN_FILTER, MAG_FILTER, MIP_FILTER, ADDRESS) \
	sampler SAMPLER_NAME = sampler_state \
	{ \
		Texture = (TEXTURE); \
		MinFilter = MIN_FILTER; \
		MagFilter = MAG_FILTER; \
		MipFilter = MIP_FILTER; \
		AddressU = ADDRESS; \
		AddressV = ADDRESS; \
		MaxAnisotropy = PR_MAX_ANISOTROPY; \
	};

CREATE_SAMPLER(sampler, SampleTex0, Tex0, LINEAR, LINEAR, LINEAR, CLAMP)
CREATE_SAMPLER(sampler, SampleTex0Point, Tex0, POINT, POINT, LINEAR, CLAMP)
CREATE_SAMPLER(sampler, SampleTex1, Tex1, LINEAR, LINEAR, LINEAR, CLAMP)
CREATE_SAMPLER(sampler, SampleTex1Wrap, Tex1, ANISOTROPIC, LINEAR, LINEAR, WRAP)
CREATE_SAMPLER(sampler, SampleTex2, Tex2, LINEAR, LINEAR, LINEAR, CLAMP)
CREATE_SAMPLER(sampler, SampleTex3Wrap, Tex3, ANISOTROPIC, LINEAR, LINEAR, WRAP)
CREATE_SAMPLER(sampler, SampleTex4, Tex4, LINEAR, LINEAR, LINEAR, CLAMP)
CREATE_SAMPLER(sampler, SampleTex5, Tex5, LINEAR, LINEAR, LINEAR, CLAMP)
CREATE_SAMPLER(samplerCUBE, SampleTex7Cube, Tex7, LINEAR, LINEAR, LINEAR, WRAP)

struct APP2VS
{
	float2 Pos0 : POSITION0;
	float4 Pos1 : POSITION1;
	float2 Tex0 : TEXCOORD0;
};

struct APP2VS_EditorDetailTextured
{
	float4 Pos0 : POSITION0;
	float4 Pos1 : POSITION1;
	float2 Tex0 : TEXCOORD0;
	float3 Normal : NORMAL;
};

struct APP2VS_VS_EditorZFill
{
	float4 Pos0 : POSITION0;
	float4 Pos1 : POSITION1;
	float2 Tex0 : TEXCOORD0;
};

struct APP2VS_SET
{
	float2 Pos0 : POSITION0;
	float4 Pos1 : POSITION1;
	float2 Tex0 : TEXCOORD0;
	float3 Normal : NORMAL;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float4 Tex0 : TEXCOORD1;
};

struct VS2PS_EditorDetail
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float4 Normal : TEXCOORD1;
	float4 Tex0 : TEXCOORD2; // .xy = Input.Pos0.xy; .zw = BiTex;
	float4 YPlaneTex : TEXCOORD3;
	float2 XPlaneTex : TEXCOORD4;
	float2 ZPlaneTex : TEXCOORD5;
};

struct VS2PS_EditorDetailPlaneMapping
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float4 Normal : TEXCOORD1;
	float4 Tex0 : TEXCOORD2; // .xy = Input.Pos0.xy; .zw = BiTex;
	float4 YPlaneTex : TEXCOORD3; // .xy = near; .zw = far;
	float4 XPlaneTex : TEXCOORD4; // .xy = near; .zw = far;
	float4 ZPlaneTex : TEXCOORD5; // .xy = near; .zw = far;
};

struct VS2PS_EditorGrid
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float4 Tex0 : TEXCOORD1;
};

struct VS2PS_EditorTopoGrid
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float3 Tex0 : TEXCOORD1; // .xy = Tex0; .z = Color;
	float4 Color : TEXCOORD2;
};

struct VS2PS_ZFill
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
};

struct VS2PS_EditorFoliage
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float2 Tex0 : TEXCOORD1;
};

struct VS2PS_LightmapGeneration
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float2 Tex0 : TEXCOORD1;
};

struct VS2PS_SET
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float3 Normal : TEXCOORD1;
	float3 Tex0 : TEXCOORD2; // .xy = Tex0; .z = Input.Pos1.x;
	float4 BiTex : TEXCOORD3; // .xy = BiTex1; .zw = BiTex2;
};

struct VS2PS_SET_ColorLightingOnly
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float4 BiTex : TEXCOORD3; // .xy = BiTex1; .zw = BiTex2;
};

struct PS2FB
{
	float4 Color : COLOR0;
	#if PR_LOG_DEPTH
		float Depth : DEPTH;
	#endif
};

float4 Ra_GetWorldPos(float2 Pos0, float2 Pos1)
{
	float4 WorldPos = 0.0;
	WorldPos.xz = (Pos0 * _ScaleTransXZ.xy) + _ScaleTransXZ.zw;
	WorldPos.yw = (Pos1 * _ScaleTransY.xy) + _ScaleTransY.zw;
	return WorldPos;
}

/*
	Terrain: Detail Texture Mode
*/

struct EditorDetail
{
	float4 HPos;
	float4 Pos;
	float4 Normal;
	float4 Tex0;
};

struct PlaneTex
{
	float4 X;
	float4 Y;
	float4 Z;
};

PlaneTex GetPlaneTex(float4 Pos0, float4 Pos1)
{
	PlaneTex Output;

	float3 Tex = float3
	(
		Pos0.x * _TexScale.x,
		-(Pos1.x * _TexScale.y),
		Pos0.y * _TexScale.z
	);

	float2 Y = Tex.xz;
	Output.Y.xy = Y * _NearTexTiling.z;
	Output.Y.zw = Y * _FarTexTiling.z;

	float2 X = Tex.zy;
	Output.X.xy = X * _NearTexTiling.xy;
	Output.X.y += _NearTexTiling.w;
	Output.X.zw = X * _FarTexTiling.xy;
	Output.X.w += _FarTexTiling.w;

	float2 Z = Tex.xy;
	Output.Z.xy = Z * _NearTexTiling.xy;
	Output.Z.y += _NearTexTiling.w;
	Output.Z.zw = Z * _FarTexTiling.xy;
	Output.Z.w += _FarTexTiling.w;

	return Output;
}

EditorDetail GetEditorDetail(float4 Pos0, float4 Pos1, float2 Tex0, float3 Normal)
{
	EditorDetail Output = (EditorDetail)0.0;

	// tl: output HPos as early as possible.
	float4 MorphedWorldPos = Ra_GetWorldPos(Pos0.xy, Pos1.xw);
	Output.HPos = mul(MorphedWorldPos, _ViewProj);
	Output.Pos = float4(MorphedWorldPos.xyz, Output.HPos.w);

	// Output depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Normal.xyz = Normal;
	Output.Tex0.xy = Pos0.xy;
	Output.Tex0.zw = ((Output.Tex0.xy * _TexScale.xz) * _BiFixTex.x) + _BiFixTex.y;

	return Output;
}

VS2PS_EditorDetail VS_EditorDetailTextured(APP2VS_EditorDetailTextured Input)
{
	VS2PS_EditorDetail Output = (VS2PS_EditorDetail)0;
	EditorDetail InitEditorDetail = GetEditorDetail(Input.Pos0, Input.Pos1, Input.Tex0, Input.Normal);

	Output.HPos = InitEditorDetail.HPos;
	Output.Pos = InitEditorDetail.Pos;
	Output.Normal = InitEditorDetail.Normal;
	Output.Tex0 = InitEditorDetail.Tex0;

	PlaneTex Plane = GetPlaneTex(Input.Pos0, Input.Pos1);
	Output.YPlaneTex.xy = Plane.Y.zw;
	Output.YPlaneTex.zw = Plane.Y.xy;
	Output.XPlaneTex = Plane.X.zw;
	Output.ZPlaneTex = Plane.Z.zw;

	return Output;
}

VS2PS_EditorDetailPlaneMapping VS_EditorDetailTexturedPlaneMapping(APP2VS_EditorDetailTextured Input)
{
	VS2PS_EditorDetailPlaneMapping Output;
	EditorDetail InitEditorDetail = GetEditorDetail(Input.Pos0, Input.Pos1, Input.Tex0, Input.Normal);

	Output.HPos = InitEditorDetail.HPos;
	Output.Pos = InitEditorDetail.Pos;
	Output.Normal = InitEditorDetail.Normal;
	Output.Tex0 = InitEditorDetail.Tex0;

	PlaneTex Plane = GetPlaneTex(Input.Pos0, Input.Pos1);
	Output.XPlaneTex = Plane.X;
	Output.YPlaneTex = Plane.Y;
	Output.ZPlaneTex = Plane.Z;

	return Output;
}

float4 GetTerrainLights(sampler SampleLightMap, float2 Tex, float4 Color)
{
	float4 LightMap = tex2D(SampleLightMap, Tex);
	return (Color * LightMap.r) + (_SunColor * (LightMap.g * 4.0)) + (_GIColor * (LightMap.b * 2.0));
}

float GetLerpValue(float CameraDistance)
{
	float4 FogRangeUnpacked = Ra_GetUnpackedFogRange();
	float Range = FogRangeUnpacked.x - FogRangeUnpacked.y;
	return smoothstep(0.0, abs(Range) * 0.25, CameraDistance);
}

float3 GetBlendValue(float3 WorldNormal)
{
	float3 BlendValue = smoothstep(_BlendMod, 1.0, abs(WorldNormal));
	float BlendSum = dot(1.0, BlendValue);
	BlendValue = (BlendSum == 0.0) ? (1.0 / 3.0) : saturate(BlendValue / BlendSum);
	return BlendValue;
}

PS2FB GetEditorDetailTextured(VS2PS_EditorDetail Input, bool UseEnvMap, bool ColorOnly)
{
	PS2FB Output = (PS2FB)0;

	float4 WorldPos = Input.Pos;
	float FogDistance = Ra_GetFogDistance(WorldPos, _CameraPos);
	float3 WorldNormal = normalize(Input.Normal.xyz);
	float LerpValue = GetLerpValue(FogDistance);
	float ScaledLerpValue = LerpValue;
	float TileMorphValue = Ra_GetTileMorphValue(FogDistance);
	float WaterLerp = saturate((_WaterHeight - WorldPos.y) / 3.0);

	float3 BlendValue = GetBlendValue(WorldNormal);
	float4 Component = tex2D(SampleTex2, Input.Tex0.zw);
	float ChartContribution = dot(Component.xyz, _ComponentSelector.xyz);

	float4 ColorMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0.zw));
	float4 LowComponent = tex2D(SampleTex5, Input.Tex0.zw);
	float4 YPlaneDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex1Wrap, Input.YPlaneTex.zw));
	float3 YPlaneLowDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex3Wrap, Input.YPlaneTex.xy)).rgb;
	float3 XPlaneLowDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex3Wrap, Input.XPlaneTex)).rgb;
	float3 ZPlaneLowDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex3Wrap, Input.ZPlaneTex)).rgb;
	float EnvMapScale = YPlaneDetailmap.a;

	float Blue = 0.0;
	Blue += (XPlaneLowDetailmap.y * BlendValue.x);
	Blue += (YPlaneLowDetailmap.x * BlendValue.y);
	Blue += (ZPlaneLowDetailmap.y * BlendValue.z);

	float LowDetailMapBlend = smoothstep(0.0, 1.0, LowComponent.r + LowComponent.g) * ScaledLerpValue;
	float LowDetailMap = lerp(1.0, YPlaneLowDetailmap.b * 2.0, LowDetailMapBlend);
	LowDetailMap *= lerp(1.0, Blue * 2.0, LowComponent.b);

	float4 DetailMap = YPlaneDetailmap;

	float4 Lights = 1.0;
	if (!ColorOnly)
	{
		Lights = GetTerrainLights(SampleTex4, Input.Tex0.zw, _PointColor);
	}

	float4 BothDetailMap = DetailMap * LowDetailMap;
	float4 OutputDetail = lerp(BothDetailMap * 2.0, LowDetailMap, LerpValue);
	float4 OutputColor = ColorMap * OutputDetail;

	if (UseEnvMap)
	{
		float3 Reflection = reflect(normalize(WorldPos.xyz - _CameraPos.xyz), WorldNormal.xyz);
		float4 EnvMapColor = RDirectXTK_SRGBToLinearEst(texCUBE(SampleTex7Cube, Reflection));
		OutputColor = lerp(OutputColor, EnvMapColor, saturate(EnvMapScale * (1.0 - LerpValue)));
	}

	Output.Color = OutputColor * Lights;
	Output.Color = lerp(Output.Color, _TerrainWaterColor, WaterLerp);
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	Output.Color.a = 1.0;
	Output.Color *= ChartContribution;

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

PS2FB GetEditorDetailTexturedPlaneMapping(VS2PS_EditorDetailPlaneMapping Input, bool UseEnvMap, bool ColorOnly)
{
	PS2FB Output = (PS2FB)0;

	float4 WorldPos = Input.Pos;
	float FogDistance = Ra_GetFogDistance(WorldPos, _CameraPos);
	float3 WorldNormal = normalize(Input.Normal);
	float LerpValue = GetLerpValue(FogDistance);
	float ScaledLerpValue = LerpValue;
	float TileMorphValue = Ra_GetTileMorphValue(FogDistance);
	float WaterLerp = saturate((_WaterHeight - WorldPos.y) / 3.0);

	float3 BlendValue = smoothstep(_BlendMod, 1.0, abs(WorldNormal));
	float BlendSum = dot(1.0, BlendValue);
	BlendValue = (BlendSum == 0.0) ? (1.0 / 3.0) : saturate(BlendValue / BlendSum);

	float4 Component = tex2D(SampleTex2, Input.Tex0.zw);
	float ChartContribution = dot(Component.xyz, _ComponentSelector.xyz);

	float4 ColorMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0.zw));
	float4 LowComponent = tex2D(SampleTex5, Input.Tex0.zw);
	float4 YPlaneDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex1Wrap, Input.YPlaneTex.xy));
	float4 XPlaneDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex1Wrap, Input.XPlaneTex.xy));
	float4 ZPlaneDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex1Wrap, Input.ZPlaneTex.xy));
	float3 YPlaneLowDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex3Wrap, Input.YPlaneTex.zw)).rgb;
	float3 XPlaneLowDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex3Wrap, Input.XPlaneTex.zw)).rgb;
	float3 ZPlaneLowDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex3Wrap, Input.ZPlaneTex.zw)).rgb;
	float EnvMapScale = YPlaneDetailmap.a;

	float Blue = 0.0;
	Blue += (XPlaneLowDetailmap.y * BlendValue.x);
	Blue += (YPlaneLowDetailmap.x * BlendValue.y);
	Blue += (ZPlaneLowDetailmap.y * BlendValue.z);

	float LowDetailMapBlend = smoothstep(0.0, 1.0, LowComponent.r + LowComponent.g) * ScaledLerpValue;
	float LowDetailMap = lerp(1.0, YPlaneLowDetailmap.b * 2.0, LowDetailMapBlend);
	LowDetailMap *= lerp(1.0, Blue * 2.0, LowComponent.b);

	float4 DetailMap = 0.0;
	DetailMap += (YPlaneDetailmap * BlendValue.y);
	DetailMap += (XPlaneDetailmap * BlendValue.x);
	DetailMap += (ZPlaneDetailmap * BlendValue.z);

	float4 Lights = 1.0;
	if (!ColorOnly)
	{
		Lights = GetTerrainLights(SampleTex4, Input.Tex0.zw, _PointColor);
	}

	float4 BothDetailMap = DetailMap * LowDetailMap;
	float4 OutputDetail = lerp(BothDetailMap * 2.0, LowDetailMap, LerpValue);
	float4 OutputColor = ColorMap * OutputDetail;

	if (UseEnvMap)
	{
		float3 Reflection = reflect(normalize(WorldPos.xyz - _CameraPos.xyz), WorldNormal.xyz);
		float4 EnvMapColor = RDirectXTK_SRGBToLinearEst(texCUBE(SampleTex7Cube, Reflection));
		OutputColor = lerp(OutputColor, EnvMapColor, saturate(EnvMapScale * (1.0 - LerpValue)));
	}

	Output.Color = OutputColor * Lights;
	Output.Color = lerp(Output.Color, _TerrainWaterColor, WaterLerp);
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	Output.Color.a = 1.0;
	Output.Color *= ChartContribution;

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

#define CREATE_PS_EDITORDETAILTEXTURED(INPUT_VS_STRUCT, PS_NAME, FUNCTION, ENVMAP, COLOR_ONLY) \
	PS2FB PS_NAME(INPUT_VS_STRUCT Input) \
	{ \
		return FUNCTION(Input, ENVMAP, COLOR_ONLY); \
	}

CREATE_PS_EDITORDETAILTEXTURED(VS2PS_EditorDetail, PS_EditorDetailTextured, GetEditorDetailTextured, false, false)
CREATE_PS_EDITORDETAILTEXTURED(VS2PS_EditorDetailPlaneMapping, PS_EditorDetailTextured_PlaneMapping, GetEditorDetailTexturedPlaneMapping, false, false)
CREATE_PS_EDITORDETAILTEXTURED(VS2PS_EditorDetail, PS_EditorDetailTextured_WithEnvMap, GetEditorDetailTextured, true, false)
CREATE_PS_EDITORDETAILTEXTURED(VS2PS_EditorDetail, PS_EditorDetailTexturedColorOnly, GetEditorDetailTextured, false, true)
CREATE_PS_EDITORDETAILTEXTURED(VS2PS_EditorDetailPlaneMapping, PS_EditorDetailTextured_PlaneMappingColorOnly, GetEditorDetailTexturedPlaneMapping, false, true)
CREATE_PS_EDITORDETAILTEXTURED(VS2PS_EditorDetail, PS_EditorDetailTextured_WithEnvMapColorOnly, GetEditorDetailTextured, true, true)

struct VS2PS_Debug
{
	float4 HPos : POSITION;
	#if PR_DEBUG_POSITION
		float4 DebugPos : TEXCOORD0;
	#elif PR_DEBUG_DEPTH
		float DebugDepth : TEXCOORD0;
	#elif PR_DEBUG_NORMALS
		float4 DebugNormal : TEXCOORD0;
	#endif
};

VS2PS_Debug VS_Debug(APP2VS_EditorDetailTextured Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

	float4 MorphedWorldPos = Ra_GetWorldPos(Input.Pos0.xy, Input.Pos1.xw);
	Output.HPos = mul(MorphedWorldPos, _ViewProj);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = MorphedWorldPos.xyz;
		#if PR_LOG_DEPTH
			Output.DebugPos.w = LogDepth;
		#endif
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = LogDepth;
	#elif PR_DEBUG_NORMALS
		Output.DebugNormal.xyz = Input.Normal;
		#if PR_LOG_DEPTH
			Output.DebugNormal.w = LogDepth;
		#endif
	#endif

	return Output;
}

VS2PS_Debug VS_Debug_SET(APP2VS_SET Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

	float4 WorldPos = 0.0;
	WorldPos.xz = mul(float4(Input.Pos0.xy, 0.0, 1.0), _SETTransXZ).xy;
	WorldPos.yw = (Input.Pos1.xw * _ScaleTransY.xy) + _ScaleTransY.zw;
	Output.HPos = mul(WorldPos, _ViewProj);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = WorldPos.xyz;
		#if PR_LOG_DEPTH
			Output.DebugPos.w = LogDepth;
		#endif
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = LogDepth;
	#elif PR_DEBUG_NORMALS
		Output.DebugNormal.xyz = Input.Normal;
		#if PR_LOG_DEPTH
			Output.DebugNormal.w = LogDepth;
		#endif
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
		Output.Color = float4(RGraphics_ConvertSNORMtoUNORM_FLT3(normalize(Input.DebugNormal.xyz)), 1.0);
		#if PR_LOG_DEPTH
			Output.Depth = RDepth_ApplyLogarithmicDepth(Input.DebugNormal.w);
		#endif
	#elif PR_DEBUG_OVERDRAW || PR_DEBUG_WIREFRAME
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_TERRAIN, 1.0);
	#endif

	return Output;
}

struct VS2PS_Debug_NoNormal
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
	#endif
};

VS2PS_Debug_NoNormal VS_Debug_Basic(APP2VS Input)
{
	VS2PS_Debug_NoNormal Output = (VS2PS_Debug_NoNormal)0.0;

	float4 WorldPos = Ra_GetWorldPos(Input.Pos0.xy, Input.Pos1.xw);
	Output.HPos = mul(WorldPos, _ViewProj);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = WorldPos.xyz;
		#if PR_LOG_DEPTH
			Output.DebugPos.w = LogDepth;
		#endif
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = LogDepth;
	#elif PR_DEBUG_NORMALS
		#if PR_LOG_DEPTH
			Output.DebugLogDepth = LogDepth;
		#endif
	#endif

	return Output;
}

VS2PS_Debug_NoNormal VS_Debug_ZFill(APP2VS_VS_EditorZFill Input)
{
	VS2PS_Debug_NoNormal Output = (VS2PS_Debug_NoNormal)0.0;

	float4 WorldPos = Ra_GetWorldPos(Input.Pos0.xy, Input.Pos1.xw);
	Output.HPos = mul(WorldPos, _ViewProj);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = WorldPos.xyz;
		#if PR_LOG_DEPTH
			Output.DebugPos.w = LogDepth;
		#endif
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = LogDepth;
	#elif PR_DEBUG_NORMALS
		#if PR_LOG_DEPTH
			Output.DebugLogDepth = LogDepth;
		#endif
	#endif

	return Output;
}

PS2FB PS_Debug_NoNormal(VS2PS_Debug_NoNormal Input)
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
	#elif PR_DEBUG_OVERDRAW || PR_DEBUG_WIREFRAME
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_TERRAIN, 1.0);
	#endif

	return Output;
}

#if PR_DEBUG_MODE
	#define PR_EDT_ALPHA_BLEND FALSE
	#define PR_EDT_VS VS_Debug()
	#define PR_EDT_PS PS_Debug()
	#define PR_EDB_VS VS_Debug_Basic()
	#define PR_EDB_PS PS_Debug_NoNormal()
#else
	#define PR_EDT_ALPHA_BLEND TRUE
	#define PR_EDT_VS VERTEX_SHADER
	#define PR_EDT_PS PIXEL_SHADER
	#define PR_EDB_VS VERTEX_SHADER
	#define PR_EDB_PS PIXEL_SHADER
#endif

#define CREATE_PASS_EDITORDETAILTEXTURED(PASS_NAME, VERTEX_SHADER, PIXEL_SHADER) \
	pass PASS_NAME \
	{ \
		CullMode = CW; \
		AlphaBlendEnable = PR_EDT_ALPHA_BLEND; \
		SrcBlend = ONE; \
		DestBlend = ONE; \
		ZEnable = TRUE; \
		ZWriteEnable = TRUE; \
		ZFunc = PR_ZFUNC_WITHEQUAL; \
		ColorWriteEnable = RED|BLUE|GREEN|ALPHA; \
		VertexShader = compile vs_3_0 PR_EDT_VS; \
		PixelShader = compile ps_3_0 PR_EDT_PS; \
	}

technique EditorDetailTextured
{
	CREATE_PASS_EDITORDETAILTEXTURED(topDownMapping, VS_EditorDetailTextured(), PS_EditorDetailTextured())
	CREATE_PASS_EDITORDETAILTEXTURED(planeMapping, VS_EditorDetailTexturedPlaneMapping(), PS_EditorDetailTextured_PlaneMapping())
	CREATE_PASS_EDITORDETAILTEXTURED(topDownMappingWithEnvMap, VS_EditorDetailTextured(), PS_EditorDetailTextured_WithEnvMap())

	CREATE_PASS_EDITORDETAILTEXTURED(topDownMappingColorOnly, VS_EditorDetailTextured(), PS_EditorDetailTexturedColorOnly())
	CREATE_PASS_EDITORDETAILTEXTURED(planeMappingColorOnly, VS_EditorDetailTexturedPlaneMapping(), PS_EditorDetailTextured_PlaneMappingColorOnly())
	CREATE_PASS_EDITORDETAILTEXTURED(topDownMappingWithEnvMapColorOnly, VS_EditorDetailTextured(), PS_EditorDetailTextured_WithEnvMapColorOnly())
}

/*
	[DISPLAY SHADERS]
*/

VS2PS VS_Basic(APP2VS Input)
{
	VS2PS Output = (VS2PS)0;

	float4 WorldPos = float4(Ra_GetWorldPos(Input.Pos0.xy, Input.Pos1.xw).xyz, 1.0);
	Output.HPos = mul(WorldPos, _ViewProj);

	Output.Pos = float4(WorldPos.xyz, Output.HPos.w);

	// Output depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Tex0.xy = Input.Tex0;
	Output.Tex0.zw = (Input.Tex0 * _BiFixTex.x) + _BiFixTex.y;

	return Output;
}

PS2FB PS_Basic(VS2PS Input)
{
	PS2FB Output = (PS2FB)0;

	float4 WorldPos = Input.Pos;
	float FogDistance = Ra_GetFogDistance(WorldPos, _CameraPos);
	float4 Color = _PointColor * saturate(WorldPos.y - _WaterHeight - POINT_WATER_BIAS);

	float4 ColorMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0.xy));
	float4 Light = GetTerrainLights(SampleTex1, Input.Tex0.zw, Color * 2.0);
	float4 OutputColor = float4(ColorMap.rgb * Light.rgb, 1.0);

	Output.Color = OutputColor;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

PS2FB PS_Basic_LightOnly(VS2PS Input)
{
	PS2FB Output = (PS2FB)0;
	float FogDistance = Ra_GetFogDistance(Input.Pos, _CameraPos);

	float4 Light = GetTerrainLights(SampleTex1, Input.Tex0.zw, _PointColor * 2.0);
	Light.a = 1.0;

	Output.Color = Light * 0.5;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

PS2FB PS_Basic_HemimapLightOnly(VS2PS Input)
{
	PS2FB Output = (PS2FB)0;
	float FogDistance = Ra_GetFogDistance(Input.Pos, _CameraPos);

	float4 LightMap = tex2D(SampleTex1, Input.Tex0.zw);
	LightMap.a = 1.0;

	float LightG = LightMap.g * 2.0;
	Output.Color = LightG * LightG;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

PS2FB PS_Basic_ColorOnly(VS2PS Input)
{
	PS2FB Output = (PS2FB)0;
	float FogDistance = Ra_GetFogDistance(Input.Pos, _CameraPos);

	float4 ColorMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0.xy));
	ColorMap.a = 1.0;

	Output.Color = ColorMap;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

PS2FB PS_Basic_ColorOnlyPointFilter(VS2PS Input)
{
	PS2FB Output = (PS2FB)0;
	float FogDistance = Ra_GetFogDistance(Input.Pos, _CameraPos);

	float4 ColorMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0Point, Input.Tex0.xy));
	ColorMap.a = 1.0;

	Output.Color = ColorMap;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

technique t0 <
	int DetailLevel = DLUltraHigh+DLVeryHigh;
	int Compatibility = CMPR300+CMPNV3X;
>
{
	pass p0
	{
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZWriteEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_Basic();
			PixelShader = compile ps_3_0 PS_Debug_NoNormal();
		#else
			ZEnable = TRUE;
			ZWriteEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;

			VertexShader = compile vs_3_0 VS_Basic();
			PixelShader = compile ps_3_0 PS_Basic();
		#endif
	}

	pass p1 // LightOnly
	{
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				ColorWriteEnable = 0;
				AlphaBlendEnable = FALSE;
				ZEnable = FALSE;
				ZWriteEnable = FALSE;
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				AlphaBlendEnable = FALSE;
				ZEnable = TRUE;
				ZWriteEnable = TRUE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_Basic();
			PixelShader = compile ps_3_0 PS_Debug_NoNormal();
		#else
			AlphaTestEnable = FALSE;
			AlphaBlendEnable = FALSE;
			ZEnable = TRUE;
			ZWriteEnable = TRUE;

			VertexShader = compile vs_3_0 VS_Basic();
			PixelShader = compile ps_3_0 PS_Basic_LightOnly();
		#endif
	}

	pass p2 // ColorOnly
	{
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZWriteEnable = TRUE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_Basic();
			PixelShader = compile ps_3_0 PS_Debug_NoNormal();
		#else
			ZEnable = TRUE;
			ZWriteEnable = TRUE;

			VertexShader = compile vs_3_0 VS_Basic();
			PixelShader = compile ps_3_0 PS_Basic_ColorOnly();
		#endif
	}

	pass p3 // ColorOnly PointFilter
	{
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZWriteEnable = TRUE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_Basic();
			PixelShader = compile ps_3_0 PS_Debug_NoNormal();
		#else
			ZEnable = TRUE;
			ZWriteEnable = TRUE;

			VertexShader = compile vs_3_0 VS_Basic();
			PixelShader = compile ps_3_0 PS_Basic_ColorOnlyPointFilter();
		#endif
	}

	pass p4 // Hemimap LightOnly
	{
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				ColorWriteEnable = 0;
				AlphaBlendEnable = FALSE;
				ZEnable = FALSE;
				ZWriteEnable = FALSE;
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				AlphaBlendEnable = FALSE;
				ZEnable = TRUE;
				ZWriteEnable = TRUE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_Basic();
			PixelShader = compile ps_3_0 PS_Debug_NoNormal();
		#else
			AlphaTestEnable = FALSE;
			AlphaBlendEnable = FALSE;
			ZEnable = TRUE;
			ZWriteEnable = TRUE;

			VertexShader = compile vs_3_0 VS_Basic();
			PixelShader = compile ps_3_0 PS_Basic_HemimapLightOnly();
		#endif
	}
}

/*
	Terrain: Grid (With) Texture Mode
*/

VS2PS_EditorGrid VS_EditorGrid(APP2VS Input)
{
	VS2PS_EditorGrid Output = (VS2PS_EditorGrid)0;

	float4 WorldPos = Ra_GetWorldPos(Input.Pos0.xy, Input.Pos1.xw);
	Output.HPos = mul(WorldPos, _ViewProj);
	Output.Pos = float4(WorldPos.xyz, Output.HPos.w);

	// Output depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Tex0.xy = Input.Tex0;
	Output.Tex0.zw = Input.Tex0 * 128.0;

	return Output;
}

VS2PS_EditorTopoGrid VS_EditorTopoGrid(APP2VS Input)
{
	VS2PS_EditorTopoGrid Output = (VS2PS_EditorTopoGrid)0;

	float4 WorldPos = Ra_GetWorldPos(Input.Pos0.xy, Input.Pos1.xw);
	Output.HPos = mul(WorldPos, _ViewProj);
	Output.Pos = float4(WorldPos.xyz, Output.HPos.w);

	// Output depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Tex0.xy = Input.Tex0 * 128.0;
	Output.Tex0.z = Input.Pos1.x / 65535;

	return Output;
}

PS2FB PS_EditorGrid(VS2PS_EditorGrid Input)
{
	PS2FB Output = (PS2FB)0;
	float FogDistance = Ra_GetFogDistance(Input.Pos, _CameraPos);

	float4 ColorMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0.xy));
	float4 Grid = RDirectXTK_SRGBToLinearEst(tex2Dbias(SampleTex1Wrap, float4(Input.Tex0.zw, 0.0, -1.5)));

	Output.Color = ColorMap * Grid;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

PS2FB PS_EditorTopoGrid(VS2PS_EditorTopoGrid Input)
{
	PS2FB Output = (PS2FB)0;
	float FogDistance = Ra_GetFogDistance(Input.Pos, _CameraPos);

	float4 Grid = RDirectXTK_SRGBToLinearEst(tex2Dbias(SampleTex1Wrap, float4(Input.Tex0.xy, 0.0, -0.5)));
	float4 Color = Input.Tex0.z;

	Color += float4(0.0, 0.0, 0.3, 1.0);
	Color *= Grid;

	Output.Color = Color;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

#define CREATE_TECHNIQUE_GRID(TECHNIQUE_NAME, VERTEX_SHADER, PIXEL_SHADER) \
	technique TECHNIQUE_NAME \
	{ \
		pass p0 \
		{ \
			CullMode = CW; \
			ZEnable = TRUE; \
			ZWriteEnable = TRUE; \
			ZFunc = PR_ZFUNC_WITHEQUAL; \
			VertexShader = compile vs_3_0 PR_EDB_VS; \
			PixelShader = compile ps_3_0 PR_EDB_PS; \
		} \
	}

CREATE_TECHNIQUE_GRID(EditorGrid, VS_EditorGrid(), PS_EditorGrid())
CREATE_TECHNIQUE_GRID(EditorTopoGrid, VS_EditorTopoGrid(), PS_EditorTopoGrid())

/*
	[ZFILL SHADER]
*/

VS2PS_ZFill VS_EditorZFill(APP2VS_VS_EditorZFill Input)
{
	VS2PS_ZFill Output = (VS2PS_ZFill)0;

	float4 WorldPos = Ra_GetWorldPos(Input.Pos0.xy, Input.Pos1.xw);
	Output.HPos = mul(WorldPos, _ViewProj);
	Output.Pos = float4(WorldPos.xyz, Output.HPos.w);

	// Output depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

 	return Output;
}

PS2FB PS_EditorZFill(VS2PS_ZFill Input)
{
	PS2FB Output = (PS2FB)0;

	Output.Color = 0.0;

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

technique EditorDetailBasePass
{
	pass p0
	{
		CullMode = CW;
		ColorWriteEnable = 0;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				AlphaBlendEnable = FALSE;
				ZEnable = FALSE;
				ZWriteEnable = FALSE;
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZWriteEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_ZFill();
			PixelShader = compile ps_3_0 PS_Debug_NoNormal();
		#else
			ZEnable = TRUE;
			ZWriteEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;

			VertexShader = compile vs_3_0 VS_EditorZFill();
			PixelShader = compile ps_3_0 PS_EditorZFill();
		#endif
	}
}

/*
	Terrain: Overgrowth/Undergrowth/Materialmap Mode
*/

VS2PS_EditorFoliage VS_EditorGrowth(APP2VS Input)
{
	VS2PS_EditorFoliage Output = (VS2PS_EditorFoliage)0;

	float4 WorldPos = Ra_GetWorldPos(Input.Pos0.xy, Input.Pos1.xw);
	Output.HPos = mul(WorldPos, _ViewProj);
	Output.Pos = float4(WorldPos.xyz, Output.HPos.w);

	// Output depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Tex0 = Input.Tex0;

	return Output;
}

PS2FB PS_EditorGrowth(VS2PS_EditorFoliage Input)
{
	PS2FB Output = (PS2FB)0;
	float FogDistance = Ra_GetFogDistance(Input.Pos, _CameraPos);

	Output.Color = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0Point, Input.Tex0));
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

#define CREATE_TECHNIQUE_GROWTH(TECHNIQUE_NAME, VERTEX_SHADER, PIXEL_SHADER) \
	technique TECHNIQUE_NAME \
	{ \
		pass p0 \
		{ \
			CullMode = CW; \
			ZEnable = TRUE; \
			ZWriteEnable = TRUE; \
			ZFunc = PR_ZFUNC_WITHEQUAL; \
			ColorWriteEnable = RED|BLUE|GREEN|ALPHA; \
			VertexShader = compile vs_3_0 PR_EDB_VS; \
			PixelShader = compile ps_3_0 PR_EDB_PS; \
		} \
	}

CREATE_TECHNIQUE_GROWTH(EditorUndergrowth, VS_EditorGrowth(), PS_EditorGrowth())
CREATE_TECHNIQUE_GROWTH(EditorOvergrowth, VS_EditorGrowth(), PS_EditorGrowth())
CREATE_TECHNIQUE_GROWTH(EditorOvergrowthShadow, VS_EditorGrowth(), PS_EditorGrowth())
CREATE_TECHNIQUE_GROWTH(EditorMaterialmap, VS_EditorGrowth(), PS_EditorGrowth())

/*
	Terrain: Hemimap Mode
*/

VS2PS_EditorFoliage VS_EditorHemimap(APP2VS Input)
{
	VS2PS_EditorFoliage Output = (VS2PS_EditorFoliage)0;

	float4 WorldPos = Ra_GetWorldPos(Input.Pos0.xy, Input.Pos1.xw);
	Output.HPos = mul(WorldPos, _ViewProj);
	Output.Pos = float4(WorldPos.xyz, Output.HPos.w);

	// Output depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Tex0 = (Input.Tex0 * _TexOffset.zz) + _TexOffset.xy;
	Output.Tex0.y = 1.0 - Output.Tex0.y;

	return Output;
}

PS2FB PS_EditorHemimap(VS2PS_EditorFoliage Input)
{
	PS2FB Output = (PS2FB)0;
	float FogDistance = Ra_GetFogDistance(Input.Pos, _CameraPos);

	float4 HemiMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0));

	Output.Color = float4(HemiMap.rgb, 1.0);
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

PS2FB PS_EditorHemimapAlpha(VS2PS_EditorFoliage Input)
{
	PS2FB Output = (PS2FB)0;
	float FogDistance = Ra_GetFogDistance(Input.Pos, _CameraPos);

	float4 HemiMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0));

	Output.Color = float4(HemiMap.aaa, 1.0);
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

technique EditorHemimap
{
	pass p0
	{
		CullMode = CW;
		ColorWriteEnable = RED|BLUE|GREEN|ALPHA;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZWriteEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_Basic();
			PixelShader = compile ps_3_0 PS_Debug_NoNormal();
		#else
			ZEnable = TRUE;
			ZWriteEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;

			VertexShader = compile vs_3_0 VS_EditorHemimap();
			PixelShader = compile ps_3_0 PS_EditorHemimap();
		#endif
	}

	pass p1
	{
		CullMode = CW;
		ColorWriteEnable = RED|BLUE|GREEN|ALPHA;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				ColorWriteEnable = 0;
				AlphaBlendEnable = FALSE;
				ZEnable = FALSE;
				ZWriteEnable = FALSE;
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZWriteEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_Basic();
			PixelShader = compile ps_3_0 PS_Debug_NoNormal();
		#else
			ZEnable = TRUE;
			ZWriteEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;

			VertexShader = compile vs_3_0 VS_EditorHemimap();
			PixelShader = compile ps_3_0 PS_EditorHemimapAlpha();
		#endif
	}
}

/*
	[LIGHTMAPPING SHADERS]
*/

VS2PS_LightmapGeneration VS_LightmapGeneration_QP(APP2VS Input)
{
	VS2PS_LightmapGeneration Output = (VS2PS_LightmapGeneration)0;

	float4 WorldPos = Ra_GetWorldPos(Input.Pos0.xy, Input.Pos1.xw);
	Output.HPos = mul(WorldPos, _ViewProj);
	Output.Pos = float4(WorldPos.xyz, Output.HPos.w);

	// Output depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Tex0 = Input.Tex0;

	return Output;
}

VS2PS_LightmapGeneration VS_LightmapGeneration_SP(APP2VS Input)
{
	VS2PS_LightmapGeneration Output = (VS2PS_LightmapGeneration)0;

	float4 WorldPos = 0.0;
	WorldPos.xz = mul(float4(Input.Pos0.xy, 0.0, 1.0), _SETTransXZ).xy;
	WorldPos.yw = (Input.Pos1.xw * _ScaleTransY.xy) + _ScaleTransY.zw;
	Output.HPos = mul(WorldPos, _ViewProj);
	Output.Pos = WorldPos;

	// Output depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Tex0 = Input.Tex0;

	return Output;
}

PS2FB PS_LightmapGeneration(VS2PS Input)
{
	PS2FB Output = (PS2FB)0;

	// Output pure black.
	Output.Color = float4(0.0, 0.0, 0.0, 1.0);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

technique lightmapGeneration <
	int DetailLevel = DLUltraHigh+DLVeryHigh;
	int Compatibility = CMPR300+CMPNV3X;
>
{
	pass p0 // QuadPatchs
	{
		AlphaBlendEnable = FALSE;
		AlphaTestEnable = FALSE;
		CullMode = CW;
		ZEnable = TRUE;
		ZWriteEnable = TRUE;

		VertexShader = compile vs_3_0 VS_LightmapGeneration_QP();
		PixelShader = compile ps_3_0 PS_LightmapGeneration();
	}

	pass p0 // SurroundingPatchs
	{
		AlphaBlendEnable = FALSE;
		AlphaTestEnable = FALSE;
		CullMode = CW;
		ZEnable = TRUE;
		ZWriteEnable = TRUE;

		VertexShader = compile vs_3_0 VS_LightmapGeneration_SP();
		PixelShader = compile ps_3_0 PS_LightmapGeneration();
	}
}

/*
	[SURROUNDING EDITOR TERRAIN (SET)]
*/

VS2PS_SET VS_SET(APP2VS_SET Input)
{
	VS2PS_SET Output = (VS2PS_SET)0;

	float4 WorldPos = 0.0;
	WorldPos.xz = mul(float4(Input.Pos0.xy, 0.0, 1.0), _SETTransXZ).xy;
	WorldPos.yw = (Input.Pos1.xw * _ScaleTransY.xy) + _ScaleTransY.zw;

	Output.HPos = mul(WorldPos, _ViewProj);
	Output.Pos = float4(WorldPos.xyz, Output.HPos.w);

	// Output depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Normal = Input.Normal;
	Output.Tex0 = float3(Input.Tex0, Input.Pos1.x);
	Output.BiTex.xy = (Input.Tex0.xy * _SETBiFixTex.x) + _SETBiFixTex.y;
	Output.BiTex.zw = (Input.Tex0.xy * _SETBiFixTex2.x) + _SETBiFixTex2.y;

	return Output;
}

VS2PS_SET_ColorLightingOnly VS_SET_ColorLightingOnly(APP2VS_SET Input)
{
	VS2PS_SET_ColorLightingOnly Output = (VS2PS_SET_ColorLightingOnly)0;

	float4 WorldPos = 0.0;
	WorldPos.xz = mul(float4(Input.Pos0.xy, 0.0, 1.0), _SETTransXZ).xy;
	WorldPos.yw = (Input.Pos1.xw * _ScaleTransY.xy) + _ScaleTransY.zw;

	Output.HPos = mul(WorldPos, _ViewProj);
	Output.Pos = float4(WorldPos.xyz, Output.HPos.w);

	// Output depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.BiTex.xy = (Input.Tex0.xy * _SETBiFixTex.x) + _SETBiFixTex.y;
	Output.BiTex.zw = (Input.Tex0.xy * _SETBiFixTex2.x) + _SETBiFixTex2.y;

	return Output;
}

struct SurroundingTerrain
{
	float2 YPlane;
	float2 XPlane;
	float2 ZPlane;
};

SurroundingTerrain GetSurroundingTerrain(float3 WorldPos, float3 Tex)
{
	SurroundingTerrain Output = (SurroundingTerrain)0;

	float3 WorldTex = 0.0;
	WorldTex.x = WorldPos.x * _TexScale.x;
	WorldTex.y = -(Tex.z * _TexScale.y);
	WorldTex.z = WorldPos.z * _TexScale.z;

	// Calculate far texcoords
	Output.YPlane = (WorldTex.xz * _FarTexTiling.z);
	Output.XPlane = (WorldTex.zy * _FarTexTiling.xy) + float2(0.0, _FarTexTiling.w);
	Output.ZPlane = (WorldTex.xy * _FarTexTiling.xy) + float2(0.0, _FarTexTiling.w);

	return Output;
}

PS2FB PS_SET(VS2PS_SET Input)
{
	PS2FB Output = (PS2FB)0;

	float4 WorldPos = Input.Pos;
	float FogDistance = Ra_GetFogDistance(WorldPos, _CameraPos);
	float3 WorldNormal = normalize(Input.Normal);
	float WaterLerp = saturate((_WaterHeight - WorldPos.y) / 3.0);

	float3 BlendValue = smoothstep(_BlendMod, 1.0, abs(WorldNormal));
	float BlendSum = dot(1.0, BlendValue);
	BlendValue = (BlendSum == 0.0) ? (1.0 / 3.0) : saturate(BlendValue / BlendSum);

	SurroundingTerrain ST = GetSurroundingTerrain(WorldPos.xyz, Input.Tex0);
	float4 ColorMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.BiTex.zw));
	float4 LowComponent = tex2D(SampleTex4, Input.BiTex.zw);
	float4 YPlaneLowDetailmap = RDirectXTK_SRGBToLinearEst(RPixel_GetProceduralTiles(SampleTex3Wrap, ST.YPlane, 1.0, true));
	float4 XPlaneLowDetailmap = RDirectXTK_SRGBToLinearEst(RPixel_GetProceduralTiles(SampleTex3Wrap, ST.XPlane, 1.0, true));
	float4 ZPlaneLowDetailmap = RDirectXTK_SRGBToLinearEst(RPixel_GetProceduralTiles(SampleTex3Wrap, ST.ZPlane, 1.0, true));

	float Blue = 0.0;
	Blue += (XPlaneLowDetailmap.y * BlendValue.x);
	Blue += (YPlaneLowDetailmap.x * BlendValue.y);
	Blue += (ZPlaneLowDetailmap.y * BlendValue.z);

	float LowDetailMapBlend = smoothstep(0.0, 1.0, LowComponent.r + LowComponent.g);
	float LowDetailMap = lerp(1.0, YPlaneLowDetailmap.b * 2.0, LowDetailMapBlend);
	LowDetailMap *= lerp(1.0, Blue * 2.0, LowComponent.b);

	float4 Lights = GetTerrainLights(SampleTex1, Input.BiTex.xy, _PointColor);
	float4 OutputColor = ColorMap * LowDetailMap * Lights;
	OutputColor = lerp(OutputColor, _TerrainWaterColor, WaterLerp);

	Output.Color = OutputColor;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

PS2FB PS_SET_ColorLightingOnly(VS2PS_SET_ColorLightingOnly Input)
{
	PS2FB Output = (PS2FB)0;

	float4 WorldPos = Input.Pos;
	float FogDistance = Ra_GetFogDistance(WorldPos, _CameraPos);
	float WaterLerp = saturate((_WaterHeight - WorldPos.y) / 3.0);

	float4 ColorMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.BiTex.zw));
	float4 Lights = GetTerrainLights(SampleTex1, Input.BiTex.xy, _PointColor);

	float4 OutputColor = ColorMap * Lights;
	OutputColor = lerp(OutputColor, _TerrainWaterColor, WaterLerp);

	Output.Color = OutputColor;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

technique SurroundingEditorTerrain <
	int DetailLevel = DLUltraHigh+DLVeryHigh;
	int Compatibility = CMPR300+CMPNV3X;
>
{
	pass p0 // Normal
	{
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZWriteEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_SET();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ZEnable = TRUE;
			ZWriteEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			AlphaBlendEnable = FALSE;

			VertexShader = compile vs_3_0 VS_SET();
			PixelShader = compile ps_3_0 PS_SET();
		#endif
	}

	pass p1 // ColorLighting Only
	{
		CullMode = CW;
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				ColorWriteEnable = 0;
				AlphaBlendEnable = FALSE;
				ZEnable = FALSE;
				ZWriteEnable = FALSE;
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZWriteEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_SET();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ZEnable = TRUE;
			ZWriteEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			AlphaBlendEnable = FALSE;

			VertexShader = compile vs_3_0 VS_SET_ColorLightingOnly();
			PixelShader = compile ps_3_0 PS_SET_ColorLightingOnly();
		#endif
	}
}
