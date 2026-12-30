#line 2 "RaShaderWaterBase.fx"

/*
	This shader renders water surfaces with dynamic lighting, reflection, and transparency effects. It supports environment mapping, lightmap accumulation, shadow mapping, and specialized water rendering techniques including Fresnel effects and depth-based transparency. The shader forms the base for various water rendering variants.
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

// Affects how transparency is claculated depending on camera height.
// Try increasing/decreasing ADD_ALPHA slighty for different results
#define MAX_HEIGHT 20
#define ADD_ALPHA 0.75

// Darkness of water shadows - Lower means darker
#define SHADOW_FACTOR 0.75

// Schlick Fresnel exponent for reflection and grazing-angle opacity
#define FRESNEL_POWER 5.0

// How much of the texture color to use (vs envmap color)
#define COLOR_ENVMAP_RATIO 0.4

// Modifies heightalpha (for tweaking transparancy depending on depth)
#define APOW 1.3

float4 LightMapOffset;
Light Lights[1];

float WaterHeight;
float4 WaterScroll;
float WaterCycleTime;
float4 WaterColor;

float4 WorldSpaceCamPos;

float4 SpecularColor;
float SpecularPower;
float4 PointColor;

#if defined(DEBUG)
	#define _WaterColor float4(1.0, 0.0, 0.0, 1.0)
#else
	#define _WaterColor WaterColor
#endif

#define CREATE_SAMPLER(SAMPLER_TYPE, SAMPLER_NAME, TEXTURE, FILTER, ADDRESS) \
	SAMPLER_TYPE SAMPLER_NAME = sampler_state \
	{ \
		Texture = (TEXTURE); \
		MinFilter = FILTER; \
		MagFilter = FILTER; \
		MipFilter = LINEAR; \
		MaxAnisotropy = PR_MAX_ANISOTROPY; \
		AddressU = ADDRESS; \
		AddressV = ADDRESS; \
		AddressW = ADDRESS; \
	}; \

texture CubeMap;
CREATE_SAMPLER(samplerCUBE, SampleCubeMap, CubeMap, LINEAR, WRAP)

#if defined(USE_3DTEXTURE)
	texture WaterMap;
	CREATE_SAMPLER(sampler, SampleWaterMap, WaterMap, ANISOTROPIC, WRAP)
#else
	texture WaterMapFrame0;
	CREATE_SAMPLER(sampler, SampleWaterMap0, WaterMapFrame0, ANISOTROPIC, WRAP)

	texture WaterMapFrame1;
	CREATE_SAMPLER(sampler, SampleWaterMap1, WaterMapFrame1, ANISOTROPIC, WRAP)
#endif

texture LightMap;
CREATE_SAMPLER(sampler, SampleLightMap, LightMap, LINEAR, CLAMP)

string GlobalParameters[] =
{
	"WorldSpaceCamPos",
	"FogRange",
	"FogColor",
	"WaterCycleTime",
	"WaterScroll",
	#if defined(USE_3DTEXTURE)
		"WaterMap",
	#else
		"WaterMapFrame0",
		"WaterMapFrame1",
	#endif
	"WaterHeight",
	"WaterColor",
	// "ShadowMap"
};

string InstanceParameters[] =
{
	"ViewProjection",
	"CubeMap",
	"LightMap",
	"LightMapOffset",
	"SpecularColor",
	"SpecularPower",
	#if defined(USE_SHADOWS)
		"ShadowProjMat",
		"ShadowTrapMat",
		"ShadowMap",
	#endif
	"PointColor",
	"Lights",
	"World"
};

string reqVertexElement[] =
{
	"Position",
	"TLightMap2D"
};

struct APP2VS
{
	float4 Pos : POSITION0;
	float2 LightMap : TEXCOORD1;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;

	#if defined(USE_LIGHTMAP)
		float2 LightMapTex : TEXCOORD1;
	#endif
	#if defined(USE_SHADOWS)
		float3 ShadowTex : TEXCOORD2; // .xy = ShadowCoords.xy; .z = ShadowCoords.w;
		float2 LightZW : TEXCOORD3;
	#endif
};

struct PS2FB
{
	float4 Color : COLOR0;
	#if PR_LOG_DEPTH
		float Depth : DEPTH;
	#endif
};

VS2PS VS_Water(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	// World-space data
	float4 WorldPos = mul(Input.Pos, World);
	Output.HPos = mul(WorldPos, ViewProjection);
	Output.Pos = float4(WorldPos.xyz, Output.HPos.w);

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	// Get texture surface data
	#if defined(USE_LIGHTMAP)
		Output.LightMapTex = (Input.LightMap * LightMapOffset.xy) + LightMapOffset.zw;
	#endif
	#if defined(USE_SHADOWS)
		float2 LightZW = 0.0;
		Output.ShadowTex = Ra_GetMeshShadowProjection(WorldPos, LightZW);
		Output.LightZW = LightZW;
	#endif

	return Output;
}

#define INV_LIGHTDIR float3(0.4, 0.5, 0.6)

float3 GetWaterTex(float3 WorldPos)
{
	float3 WaterTex = 0.0;
	#if defined(USE_3DTEXTURE)
		WaterTex.xy = (WorldPos.xz / float2(29.13, 31.81)) + (WaterScroll.xy * WaterCycleTime);
		WaterTex.z = WaterCycleTime * 10.0 + dot(WaterTex.xy, float2(0.7, 1.13));
	#else
		WaterTex.xy = (WorldPos.xz / float2(99.13, 71.81));
	#endif
	return WaterTex;
}

PS2FB PS_Water(in VS2PS Input)
{
	PS2FB Output = (PS2FB)0.0;

	float4 WorldPos = Input.Pos;
	float3 WaterTex = GetWaterTex(WorldPos.xyz);
	float3 WorldLightDir = normalize(-Lights[0].dir);
	float3 WorldViewDir = WorldSpaceCamPos.xyz - WorldPos.xyz;
	float3 NWorldViewDir = normalize(WorldSpaceCamPos.xyz - WorldPos.xyz);
	float FogDistance = Ra_GetFogDistance(WorldPos, WorldSpaceCamPos);

	#if defined(USE_LIGHTMAP)
		float4 LightMap = RPixel_SampleLightMap(SampleLightMap, Input.LightMapTex.xy, PR_LIGHTMAP_SIZE_TERRAIN);
	#else
		float4 LightMap = PointColor;
	#endif

	float Shadow = LightMap.g;
	#if defined(USE_SHADOWS)
		Shadow *= RDepth_GetShadowFactor(SampleShadowMap, Input.ShadowTex, Input.LightZW);
	#endif

	#if defined(USE_3DTEXTURE)
		float3 TangentNormal = tex3D(SampleWaterMap, WaterTex);
	#else
		float3 Normal0 = RPixel_GetProceduralTiles(SampleWaterMap0, WaterTex.xy, 1.0, true).xyz;
		float3 Normal1 = RPixel_GetProceduralTiles(SampleWaterMap1, WaterTex.xy, 1.0, true).xyz;
		float3 TangentNormal = lerp(Normal0, Normal1, WaterCycleTime);
	#endif

	#if defined(TANGENTSPACE_NORMALS)
		// We flip the Y and Z components because the water-plane faces at the Y direction in world-space
		TangentNormal.xzy = normalize(RGraphics_ConvertUNORMtoSNORM_FLT3(TangentNormal.xyz));
	#else
		TangentNormal.xyz = normalize(RGraphics_ConvertUNORMtoSNORM_FLT3(TangentNormal.xyz));
	#endif

	// Initialize output factor
	float4 OutputColor = 0.0;

	// Compute Fresnel and lighting
	float Fresnel = RDirectXTK_ComputeFresnelFactor(TangentNormal, NWorldViewDir, FRESNEL_POWER);
	RDirectXTK_ColorPair Light = RDirectXTK_ComputeLights(TangentNormal, WorldLightDir, NWorldViewDir, SpecularPower, true);

	// Generate water color
	float3 Reflection = reflect(-NWorldViewDir, TangentNormal);
	float3 EnvColor = RDirectXTK_SRGBToLinearEst(texCUBE(SampleCubeMap, Reflection));
	float3 WaterBody = _WaterColor.rgb * lerp(1.0 - SHADOW_FACTOR, 1.0, Light.Diffuse * Shadow);
	float ReflectionFactor = saturate(lerp(COLOR_ENVMAP_RATIO, 1.0, Fresnel) * saturate(Shadow + SHADOW_FACTOR));
	float3 WaterLerp = lerp(WaterBody, EnvColor, ReflectionFactor);

	// Composite light on water color
	float3 LightColors = SpecularColor.rgb * (SpecularColor.a * Shadow);
	OutputColor.rgb = WaterLerp + (Light.Specular * LightColors.rgb);

	// Thermals
	if (Ra_IsTisActive())
	{
		OutputColor.rgb = float3(lerp(0.3, 0.1, TangentNormal.r), 1.0, 0.0);
	}

	OutputColor.a = saturate((LightMap.r * saturate(Fresnel + 0.5)) + _WaterColor.a);

	Output.Color = OutputColor;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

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

	float4 WorldPos = mul(Input.Pos, World);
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
	#elif PR_DEBUG_OVERDRAW || PR_DEBUG_WIREFRAME
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_WATER, 1.0);
	#endif

	return Output;
}

technique defaultShader
{
	pass p0
	{
		#if defined(ENABLE_WIREFRAME)
			FillMode = WireFrame;
		#endif

		CullMode = NONE;
		AlphaTestEnable = TRUE;
		AlphaRef = 1;
		AlphaFunc = GREATER;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;

			VertexShader = compile vs_3_0 VS_Water();
			PixelShader = compile ps_3_0 PS_Water();
		#endif
	}
}
