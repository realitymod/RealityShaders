#line 2 "RaShaderRoad.fx"

/*
	This shader renders roads in the game with diffuse and detail texture support. It handles road surface rendering with lightmap accumulation, fog effects, and special Z-fading for road edges. The shader includes support for both basic roads and roads with detail textures.
*/

#if _HEADERS_
	#include "RealityGraphics.fxh"
	#include "shared/RealityDepth.fxh"
	#include "shared/RealityPixel.fxh"
	#include "shared/RealityDirectXTK.fxh"
	#include "RaCommon.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/shared/RealityDepth.fxh"
	#include "shaders/shared/RealityPixel.fxh"
	#include "shaders/shared/RealityDirectXTK.fxh"
	#include "shaders/RaCommon.fxh"
#endif

#define LIGHT_MUL float3(0.8, 0.8, 0.4)
#define LIGHT_ADD float3(0.4, 0.4, 0.4)

float3 TerrainSunColor;
float2 RoadFadeOut;
float4 WorldSpaceCamPos;
// float RoadDepthBias;
// float RoadSlopeScaleDepthBias;

float4 PosUnpack;
float TexUnpack;

#define CREATE_SAMPLER(SAMPLER_NAME, TEXTURE, ADDRESS) \
	sampler SAMPLER_NAME = sampler_state \
	{ \
		Texture = (TEXTURE); \
		MinFilter = FILTER_STM_DIFF_MIN; \
		MagFilter = FILTER_STM_DIFF_MAG; \
		MipFilter = LINEAR; \
		MaxAnisotropy = PR_MAX_ANISOTROPY; \
		AddressU = ADDRESS; \
		AddressV = ADDRESS; \
	}; \

texture DiffuseMap;
CREATE_SAMPLER(SampleDiffuseMap, DiffuseMap, WRAP)

#if defined(USE_DETAIL)
	texture DetailMap;
	CREATE_SAMPLER(SampleDetailMap, DetailMap, WRAP)
#endif

// .rgb = Colors; .a = Lighting;
texture LightMap;
CREATE_SAMPLER(SampleAccumLightMap, LightMap, WRAP)

string GlobalParameters[] =
{
	"FogRange",
	"FogColor",
	"ViewProjection",
	"TerrainSunColor",
	"RoadFadeOut",
	"WorldSpaceCamPos",
	// "RoadDepthBias",
	// "RoadSlopeScaleDepthBias"
};

string TemplateParameters[] =
{
	"DiffuseMap",
	#if defined(USE_DETAIL)
		"DetailMap",
	#endif
};

string InstanceParameters[] =
{
	"World",
	"Transparency",
	"LightMap",
	"PosUnpack",
	"TexUnpack",
};

// INPUTS TO THE VERTEX SHADER FROM THE APP
string reqVertexElement[] =
{
	"PositionPacked",
	"TBasePacked2D",
	#if defined(USE_DETAIL)
		"TDetailPacked2D",
	#endif
};

struct APP2VS
{
	float4 Pos : POSITION0;
	float2 Tex0 : TEXCOORD0;
	#if defined(USE_DETAIL)
		float2 Tex1 : TEXCOORD1;
	#endif
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;

	float4 Tex0 : TEXCOORD1; // .xy = Tex0; .zw = Tex1;
	float4 LightTex : TEXCOORD2;
};

VS2PS VS_Road(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	float4 WorldPos = mul(Input.Pos * PosUnpack, World);
	WorldPos.y += PR_ROAD_Y_BIAS;

	Output.HPos = mul(WorldPos, ViewProjection);
	Output.Pos.xyz = WorldPos.xyz;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Tex0.xy = Input.Tex0 * TexUnpack;
	#if defined(USE_DETAIL)
		Output.Tex0.zw = Input.Tex1 * TexUnpack;
	#endif

	Output.LightTex.xy = Output.HPos.xy / Output.HPos.w;
	Output.LightTex.xy = RGraphics_ConvertSNORMtoUNORM_FLT2(Output.LightTex.xy);
	Output.LightTex.y = 1.0 - Output.LightTex.y;
	Output.LightTex.xy = Output.LightTex.xy * Output.HPos.w;
	Output.LightTex.zw = Output.HPos.zw;

	return Output;
}

RGraphics_PS2FB PS_Road(VS2PS Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	float3 WorldPos = Input.Pos.xyz;
	float ZFade = Ra_GetRoadZFade(WorldPos, WorldSpaceCamPos.xyz, RoadFadeOut);
	float FogDistance = Ra_GetFogDistance(Input.Pos, WorldSpaceCamPos);

	float4 AccumLights = RPixel_SampleLightMapProj(SampleAccumLightMap, Input.LightTex, PR_LIGHTMAP_SIZE_TERRAIN);
	float4 Diffuse = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.xy));
	#if defined(USE_DETAIL)
		float4 Detail = RDirectXTK_SRGBToLinearEst(tex2D(SampleDetailMap, Input.Tex0.zw));
		Diffuse *= Detail;
	#endif
	float3 TerrainLights = Ra_GetUnpackedAccumulatedLight(AccumLights, TerrainSunColor);

	// On thermals no shadows
	if (Ra_IsTisActive())
	{
		TerrainLights = Ra_GetUnpackedAccumulatedLight(AccumLights, 0.0);
		TerrainLights += (TerrainSunColor * 2.0);
		Diffuse.rgb *= TerrainLights;
		Diffuse.g = clamp(Diffuse.g, 0.0, 0.5);
	}
	else
	{
		Diffuse.rgb *= TerrainLights;
	}

	#if defined(NO_BLEND)
		Diffuse.a = (Diffuse.a <= 0.95) ? 1.0 : ZFade;
	#else
		Diffuse.a *= ZFade;
	#endif

	Output.Color = Diffuse;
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
		#if PR_LOG_DEPTH
			float DebugLogDepth : TEXCOORD0;
		#endif
	#endif
};

VS2PS_Debug VS_Debug(APP2VS Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

	float4 WorldPos = mul(Input.Pos * PosUnpack, World);
	WorldPos.y += PR_ROAD_Y_BIAS;
	Output.HPos = mul(WorldPos, ViewProjection);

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

RGraphics_PS2FB PS_Debug(VS2PS_Debug Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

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
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_ROAD, 1.0);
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

		CullMode = CCW;
		// DepthBias = PR_DEPTHBIAS_ROAD;
		// SlopeScaleDepthBias = PR_SLOPESCALE_ROAD;

		AlphaTestEnable = TRUE;
		AlphaFunc = GREATER;
		AlphaRef = 0;
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = FALSE;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = FALSE;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;

			VertexShader = compile vs_3_0 VS_Road();
			PixelShader = compile ps_3_0 PS_Road();
		#endif
	}
}
