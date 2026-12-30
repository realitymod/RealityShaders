#line 2 "RaShaderTrunkOG.fx"

/*
	This shader renders lighting for tree-trunk overgrowth objects. It handles specialized rendering for overgrowth tree trunks with dynamic lighting, fog effects, and LOD scaling. The shader is optimized for foliage and environmental objects.
*/

#if _HEADERS_
	#include "RealityGraphics.fxh"
	#include "shared/RealityDepth.fxh"
	#include "shared/RealityDirectXTK.fxh"
	#include "RaCommon.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/shared/RealityDepth.fxh"
	#include "shaders/shared/RealityDirectXTK.fxh"
	#include "shaders/RaCommon.fxh"
#endif

float4 OverGrowthAmbient;
float4 ObjectSpaceCamPos;
float4 WorldSpaceCamPos;
float4 PosUnpack;
Light Lights[1];

texture DiffuseMap;
sampler SampleDiffuseMap = sampler_state
{
	Texture = (DiffuseMap);
	MinFilter = LINEAR;
	MagFilter = LINEAR;
	MipFilter = LINEAR;
	AddressU = WRAP;
	AddressV = WRAP;
};

string GlobalParameters[] =
{
	"GlobalTime",
	"FogRange",
	"FogColor",
	"WorldSpaceCamPos",
};

string TemplateParameters[] =
{
	"PosUnpack",
	"DiffuseMap",
};

string InstanceParameters[] =
{
	"WorldViewProjection",
	"World",
	"Lights",
	"ObjectSpaceCamPos",
	"OverGrowthAmbient",
	"Transparency",
};

// INPUTS TO THE VERTEX SHADER FROM THE APP
string reqVertexElement[] =
{
	"Position",
	"Normal",
	"TBase2D"
};

struct APP2VS
{
	float4 Pos : POSITION0;
	float3 Normal : NORMAL;
	float2 Tex0 : TEXCOORD0;
};

struct WorldSpace
{
	float3 Pos;
	float3 LightDir;
	float3 Normal;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float2 Tex0 : TEXCOORD1;
	float3 Lighting : TEXCOORD2;
};

struct PS2FB
{
	float4 Color : COLOR0;
	#if PR_LOG_DEPTH
		float Depth : DEPTH;
	#endif
};

/*
	Reconstruct OverGrowth world-space position (World lacks batch world translation):

	1. ObjectPos *= PosUnpack.xyz

		Scales vertex to world meters relative to the batch origin (e.g., center of the tree batch at (0,0,0)).

	2. WorldSpaceCamPos.xyz - ObjectSpaceCamPos.xyz

		Finds the world-space position of that batch origin.

	3. ObjectPos + (...)

		Offsets from the batch origin to each mesh's (and vertex's) true world position within the batch for FogDistance and lighting.
*/

WorldSpace GetWorldSpaceData(float3 ObjectPos, float3 ObjectNormal)
{
	WorldSpace Output = (WorldSpace)0.0;

	// Compute unpacked world position
	ObjectPos *= PosUnpack.xyz;
	Output.Pos = ObjectPos + (WorldSpaceCamPos.xyz - ObjectSpaceCamPos.xyz);

	Output.LightDir = normalize(Ra_GetWorldLightDir(-Lights[0].dir));
	Output.Normal = Ra_GetWorldNormal(RGraphics_ConvertUNORMtoSNORM_FLT3(ObjectNormal));

	return Output;
}

VS2PS VS_TrunkOG(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	Output.HPos = mul(float4(Input.Pos.xyz, 1.0), WorldViewProjection);

	// Transform our object-space vertex position and normal into world-space
	WorldSpace WS = GetWorldSpaceData(Input.Pos.xyz, Input.Normal);

	// World-space data
	Output.Pos = float4(WS.Pos, Output.HPos.w);

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	// Pass-through tex
	Output.Tex0 = DECODE_SHORT(Input.Tex0);

	// Compute vertex lighting
	float LODScale = DECODE_SHORT(Input.Pos.w);
	float HalfNL = RDirectXTK_GetHalfNL(WS.Normal, WS.LightDir);
	float3 AmbientRGB = OverGrowthAmbient.rgb * LODScale;
	float3 DiffuseRGB = HalfNL * (Lights[0].color.rgb * LODScale);
	Output.Lighting = AmbientRGB + DiffuseRGB;

	return Output;
}

// There will be small differences between this lighting and the one produced by the static mesh shader,
// not enough to worry about, ambient is added here and lerped in the static mesh, etc
// NOTE: could be an issue at some point.
PS2FB PS_TrunkOG(VS2PS Input)
{
	PS2FB Output = (PS2FB)0.0;

	// World-space data
	float4 WorldPos = Input.Pos;
	float FogDistance = Ra_GetFogDistance(WorldPos, WorldSpaceCamPos);

	// Get textures
	float4 DiffuseMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.xy));

	float4 OutputColor = 0.0;
	OutputColor.rgb = RDirectXTK_CompositeLights(DiffuseMap.rgb, Input.Lighting, 0.0, 0.0) * 2.0;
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

	Output.HPos = mul(float4(Input.Pos.xyz, 1.0), WorldViewProjection);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = (Input.Pos.xyz * PosUnpack.xyz) + (WorldSpaceCamPos.xyz - ObjectSpaceCamPos.xyz);
		#if PR_LOG_DEPTH
			Output.DebugPos.w = LogDepth;
		#endif
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = LogDepth;
	#elif PR_DEBUG_NORMALS
		Output.DebugNormal.xyz = Ra_GetWorldNormal(RGraphics_ConvertUNORMtoSNORM_FLT3(Input.Normal));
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
			VertexShader = compile vs_3_0 VS_TrunkOG();
			PixelShader = compile ps_3_0 PS_TrunkOG();
		#endif
	}
}
