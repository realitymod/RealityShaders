#line 2 "Decals.fx"

/*
	Handles decal rendering for surface details and effects.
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

/*
	[Attributes from app]
*/

float4x4 _WorldViewProjection : WorldViewProjection;
float4x3 _InstanceTransformations[10]: InstanceTransformations;
float4x4 _ShadowTransformations[10] : ShadowTransformations;
float4 _ShadowViewPortMaps[10] : ShadowViewPortMaps;

// offset x/y heightmapsize z / hemilerpbias w
// float4 _HemiMapInfo : HemiMapInfo;
// float4 _SkyColor : SkyColor;
float4 _AmbientColor : AmbientColor;
float4 _SunColor : SunColor;
float4 _SunDirection : SunDirection;
float2 _DecalFadeDistanceAndInterval : DecalFadeDistanceAndInterval = float2(100.0, 30.0);

/*
	[Textures and samplers]
*/

#define CREATE_SAMPLER(SAMPLER_NAME, TEXTURE, ADDRESS) \
	sampler SAMPLER_NAME = sampler_state \
	{ \
		Texture = (TEXTURE); \
		MinFilter = LINEAR; \
		MagFilter = LINEAR; \
		MipFilter = LINEAR; \
		AddressU = ADDRESS; \
		AddressV = ADDRESS; \
	};

texture Tex0: TEXLAYER0;
CREATE_SAMPLER(SampleTex0, Tex0, CLAMP)

texture Tex1: HemiMapTexture;

texture DecalShadowMap: ShadowMapTex;
CREATE_SHADOW_SAMPLER(SampleDecalShadowMap, DecalShadowMap)

texture DecalShadowMapOccluder: ShadowMapOccluderTex;
CREATE_SHADOW_SAMPLER(SampleDecalShadowMapOccluder, DecalShadowMapOccluder)

struct APP2VS
{
	float4 Pos : POSITION;
	float4 P_Tex_Index_Alpha : TEXCOORD0; // .xy = Tex; .z = Index; .w = Alpha;
	float4 Normal : NORMAL;
	float4 Color : COLOR;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float3 Normal : TEXCOORD1;
	float4 Color : TEXCOORD2;

	float2 Tex0 : TEXCOORD3;
	float3 ShadowTex : TEXCOORD4; // .xy = ShadowCoords.xy; .z = ShadowCoords.w;
	float4 ViewPortMap : TEXCOORD5;
	float2 LightZW : TEXCOORD6;
};

VS2PS GetVertexDecals(APP2VS Input, bool UseShadow)
{
	VS2PS Output = (VS2PS)0.0;

	float Index = Input.P_Tex_Index_Alpha.z;
	float4x3 WorldMat = _InstanceTransformations[Index];
	float3 WorldPos = mul(Input.Pos, WorldMat);

	Output.HPos = mul(float4(WorldPos, 1.0), _WorldViewProjection);
	Output.Pos = Output.HPos;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Normal = normalize(mul(Input.Normal.xyz, (float3x3)WorldMat));
	Output.Color = float4(Input.Color.rgb, Input.P_Tex_Index_Alpha.a);

	Output.Tex0 = Input.P_Tex_Index_Alpha.xy;
	if (UseShadow)
	{
		float4 ShadowCoords = mul(float4(WorldPos, 1.0), _ShadowTransformations[Index]);
		Output.ShadowTex = ShadowCoords.xyw;
		Output.LightZW = ShadowCoords.zw;
		Output.ViewPortMap = _ShadowViewPortMaps[Index];
	}

	return Output;
}

VS2PS VS_Decals(APP2VS Input)
{
	return GetVertexDecals(Input, false);
}

float4 GetPixelDecals(VS2PS Input, bool UseShadow)
{
	float3 Normals = normalize(Input.Normal.xyz);

	float Fade = 1.0 - saturate((Input.Pos.z - _DecalFadeDistanceAndInterval.x) / _DecalFadeDistanceAndInterval.y);
	float Alpha = saturate(Fade * Input.Color.a);
	float Shadow = 1.0;

	if (UseShadow)
	{
		float2 ClampedUV = clamp(Input.ShadowTex.xy / Input.ShadowTex.z, Input.ViewPortMap.xy, Input.ViewPortMap.zw);
		Shadow = RDepth_GetShadowFactor(SampleDecalShadowMap, float3(ClampedUV, 1.0), Input.LightZW);
	}

	float4 DiffuseMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0));
	float HalfNL = RDirectXTK_GetHalfNL(Normals, -_SunDirection.xyz);
	float3 Diffuse = (HalfNL * _SunColor) * Shadow;

	float3 Lighting = (_AmbientColor.rgb + Diffuse) * Input.Color.rgb;
	float4 OutputColor = DiffuseMap * float4(Lighting, Alpha);

	return OutputColor;
}

RGraphics_PS2FB PS_Decals(VS2PS Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;
	float FogDistance = Ra_GetFogDistance(Input.Pos, 0.0);

	Output.Color = GetPixelDecals(Input, false);
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

	// CullMode is set to CW by default so that the straps on the crates can render over it.
	// Setting to NONE fixes the glass decal effect not showing on both sides
	
#define GET_RENDERSTATES_DECAL \
	CullMode = CW; \
	ZEnable = TRUE; \
	ZFunc = PR_ZFUNC_WITHEQUAL; \
	ZWriteEnable = FALSE; \
	AlphaBlendEnable = TRUE; \
	SrcBlend = SRCALPHA; \
	DestBlend = INVSRCALPHA;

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

	float Index = Input.P_Tex_Index_Alpha.z;
	float4x3 WorldMat = _InstanceTransformations[Index];
	float3 WorldPos = mul(Input.Pos, WorldMat);
	Output.HPos = mul(float4(WorldPos, 1.0), _WorldViewProjection);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = WorldPos;
		#if PR_LOG_DEPTH
			Output.DebugPos.w = LogDepth;
		#endif
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = LogDepth;
	#elif PR_DEBUG_NORMALS
		Output.DebugNormal.xyz = normalize(mul(Input.Normal.xyz, (float3x3)WorldMat));
		#if PR_LOG_DEPTH
			Output.DebugNormal.w = LogDepth;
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
		Output.Color = float4(RGraphics_ConvertSNORMtoUNORM_FLT3(normalize(Input.DebugNormal.xyz)), 1.0);
		#if PR_LOG_DEPTH
			Output.Depth = RDepth_ApplyLogarithmicDepth(Input.DebugNormal.w);
		#endif
	#elif PR_DEBUG_OVERDRAW || PR_DEBUG_WIREFRAME
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_DECAL, 1.0);
	#endif

	return Output;
}

technique Decal
<
	int Declaration[] =
	{
		// StreamNo, DataType, Usage, UsageIdx
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_POSITION, 0 },
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_NORMAL, 0 },
		{ 0, D3DDECLTYPE_D3DCOLOR, D3DDECLUSAGE_COLOR, 0 },
		{ 0, D3DDECLTYPE_FLOAT4, D3DDECLUSAGE_TEXCOORD, 0 },
		DECLARATION_END	// End macro
	};
>
{
	pass p0
	{
		GET_RENDERSTATES_DECAL
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaFunc = GREATER;
			AlphaRef = 0;

			VertexShader = compile vs_3_0 VS_Decals();
			PixelShader = compile ps_3_0 PS_Decals();
		#endif
	}

	pass p1
	{
		GET_RENDERSTATES_DECAL
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaFunc = GREATER;
			AlphaRef = 0;

			VertexShader = compile vs_3_0 VS_Decals();
			PixelShader = compile ps_3_0 PS_Decals();
		#endif
	}
}
