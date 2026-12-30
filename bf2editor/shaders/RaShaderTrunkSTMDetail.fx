#line 2 "RaShaderTrunkSTMDetail.fx"

/*
	This shader renders lighting for objects with characteristics of tree-trunks (e.g., poles). It handles specialized rendering for trunk-like objects with diffuse and detail texture support, dynamic lighting, shadow mapping, and fog effects. The shader is optimized for environmental props and structural elements.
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

#if !defined(_HASSHADOW_)
	#define _HASSHADOW_ 0
#endif

// float3 TreeSkyColor;
float4 OverGrowthAmbient;
float4 PosUnpack;
float2 NormalUnpack;
float TexUnpack;
float4 WorldSpaceCamPos;
Light Lights[1];

#define CREATE_SAMPLER(SAMPLER_NAME, TEXTURE) \
	sampler SAMPLER_NAME = sampler_state \
	{ \
		Texture = (TEXTURE); \
		MinFilter = LINEAR; \
		MagFilter = LINEAR; \
		MipFilter = LINEAR; \
		AddressU = WRAP; \
		AddressV = WRAP; \
	}; \

texture DetailMap;
CREATE_SAMPLER(SampleDetailMap, DetailMap)

texture DiffuseMap;
CREATE_SAMPLER(SampleDiffuseMap, DiffuseMap)

string GlobalParameters[] =
{
	#if _HASSHADOW_
		"ShadowMap",
	#endif
	"FogRange",
	"FogColor",
	"WorldSpaceCamPos"
};

string TemplateParameters[] =
{
	"PosUnpack",
	"NormalUnpack",
	"TexUnpack",
	"DiffuseMap",
	#if !defined(BASEDIFFUSEONLY)
		"DetailMap",
	#endif
};

string InstanceParameters[] =
{
	#if _HASSHADOW_
		"ShadowProjMat",
		"ShadowTrapMat",
	#endif
	"WorldViewProjection",
	"Transparency",
	"Lights",
	"OverGrowthAmbient",
	"World"
};

// INPUTS TO THE VERTEX SHADER FROM THE APP
string reqVertexElement[] =
{
	"PositionPacked",
	"NormalPacked8",
	"TBasePacked2D",
	#if !defined(BASEDIFFUSEONLY)
		"TDetailPacked2D",
	#endif
};

struct APP2VS
{
	float4 Pos : POSITION0;
	float3 Normal : NORMAL;
	float2 Tex0 : TEXCOORD0;
	#if !defined(BASEDIFFUSEONLY)
		float2 Tex1 : TEXCOORD1;
	#endif
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float4 Tex0 : TEXCOORD1; // .xy = Tex0 (Diffuse); .zw = Tex1 (Detail);
	float3 Lighting : TEXCOORD2;
	#if _HASSHADOW_
		float3 TexShadow : TEXCOORD3; // .xy = ShadowCoords.xy; .z = ShadowCoords.w;
		float2 LightZW : TEXCOORD4;
	#endif
};

struct PS2FB
{
	float4 Color : COLOR0;
	#if PR_LOG_DEPTH
		float Depth : DEPTH;
	#endif
};

VS2PS VS_TrunkSTMDetail(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	// Object-space data
	float4 ObjectPos = Input.Pos * PosUnpack;
	float3 ObjectNormal = Input.Normal * NormalUnpack.x + NormalUnpack.y;

	// Output HPos
	Output.HPos = mul(float4(ObjectPos.xyz, 1.0), WorldViewProjection);

	// World-space data
	float3 WorldPos = Ra_GetWorldPos(ObjectPos.xyz);
	Output.Pos = float4(WorldPos, Output.HPos.w);

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	// Get surface-space data
	Output.Tex0.xy = Input.Tex0 * TexUnpack;
	#if !defined(BASEDIFFUSEONLY)
		Output.Tex0.zw = Input.Tex1 * TexUnpack;
	#endif

	// Get lighting
	float3 WorldNormal = Ra_GetWorldNormal(ObjectNormal);
	float3 WorldLightDir = normalize(Ra_GetWorldLightDir(-Lights[0].dir));
	float3 WorldViewDir = normalize(WorldSpaceCamPos.xyz - WorldPos);

	// Get lighting
	float HalfNL = RDirectXTK_GetHalfNL(WorldNormal, WorldLightDir);
	Output.Lighting = Lights[0].color.rgb * HalfNL;

	#if _HASSHADOW_
		float2 LightZW = 0.0;
		Output.TexShadow = Ra_GetMeshShadowProjection(float4(ObjectPos.xyz, 1.0), LightZW, false);
		Output.LightZW = LightZW;
	#endif

	return Output;
}

PS2FB PS_TrunkSTMDetail(VS2PS Input)
{
	PS2FB Output = (PS2FB)0.0;

	// World-space data
	float4 WorldPos = Input.Pos;
	float FogDistance = Ra_GetFogDistance(WorldPos, WorldSpaceCamPos);

	// Texture data
	float4 DiffuseMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.xy));
	#if !defined(BASEDIFFUSEONLY)
		float4 DetailMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleDetailMap, Input.Tex0.zw));
		DiffuseMap *= DetailMap;
	#endif

	// Get diffuse lighting
	#if _HASSHADOW_
		float Shadow = RDepth_GetShadowFactor(SampleShadowMap, Input.TexShadow, Input.LightZW);
	#else
		float Shadow = 1.0;
	#endif

	float4 OutputColor = 0.0;
	OutputColor.rgb = RDirectXTK_CompositeLights(DiffuseMap.rgb, OverGrowthAmbient.rgb, Input.Lighting * Shadow, 0.0) * 2.0;
	OutputColor.a = Transparency.a * 2.0;

	Output.Color = OutputColor;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
};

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

VS2PS_Debug VS_Debug(APP2VS Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

	float4 ObjectPos = Input.Pos * PosUnpack;
	Output.HPos = mul(float4(ObjectPos.xyz, 1.0), WorldViewProjection);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = Ra_GetWorldPos(ObjectPos.xyz);
		#if PR_LOG_DEPTH
			Output.DebugPos.w = LogDepth;
		#endif
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = LogDepth;
	#elif PR_DEBUG_NORMALS
		float3 ObjectNormal = Input.Normal * NormalUnpack.x + NormalUnpack.y;
		Output.DebugNormal.xyz = Ra_GetWorldNormal(ObjectNormal);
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
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_TRUNK, 1.0);
	#endif

	return Output;
}

technique defaultTechnique
{
	pass p0
	{
		#if defined(ENABLE_WIREFRAME)
			FillMode = WireFrame;
		#endif

		AlphaTestEnable = (AlphaTest);
		AlphaRef = PR_ALPHA_REF; // temporary hack by johan because "m_shaderSettings.m_alphaTestRef = 127" somehow doesn't work

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			VertexShader = compile vs_3_0 VS_TrunkSTMDetail();
			PixelShader = compile ps_3_0 PS_TrunkSTMDetail();
		#endif
	}
}
