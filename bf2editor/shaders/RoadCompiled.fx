#line 2 "RoadCompiled.fx"

/*
	This shader renders lighting for compiled roads with texture blending and fade-out effects. It handles road surface rendering with specialized shaders for pre-compiled road geometry and applies distance-based fading.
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

float4x4 _WorldViewProj : WorldViewProjection;
float _TexBlendFactor : TexBlendFactor;
float2 _FadeoutValues : FadeOut;
float4 _LocalEyePos : LocalEye;
float4 _CameraPos : CAMERAPOS;
float _ScaleY : SCALEY;
float4 _SunColor : SUNCOLOR;
float4 _GIColor : GICOLOR;

float4 _TexProjOffset : TEXPROJOFFSET;
float4 _TexProjScale : TEXPROJSCALE;

#define CREATE_SAMPLER(SAMPLER_NAME, TEXTURE, ADDRESS_U, ADDRESS_V) \
	sampler SAMPLER_NAME = sampler_state \
	{ \
		Texture = (TEXTURE); \
		MinFilter = FILTER_ROAD_DIFF_MIN; \
		MagFilter = FILTER_ROAD_DIFF_MAG; \
		MipFilter = LINEAR; \
		MaxAnisotropy = PR_MAX_ANISOTROPY; \
		AddressU = ADDRESS_U; \
		AddressV = ADDRESS_V; \
	}; \

texture DetailMap0 : TEXLAYER3;
CREATE_SAMPLER(SampleDetailMap0, DetailMap0, CLAMP, WRAP)

texture DetailMap1 : TEXLAYER4;
CREATE_SAMPLER(SampleDetailMap1, DetailMap1, WRAP, WRAP)

texture LightMap : TEXLAYER2;
CREATE_SAMPLER(SampleLightMap, LightMap, CLAMP, CLAMP)

struct APP2VS
{
	float4 Pos : POSITION;
	float2 Tex0 : TEXCOORD0;
	float2 Tex1 : TEXCOORD1;
	// float4 MorphDelta: POSITION1;
	float Alpha : TEXCOORD2;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0; // .xyz = VertexPos; .w = Alpha;

	float4 Tex0 : TEXCOORD1; // .xy = Tex0; .zw = Tex1
	float4 LightTex : TEXCOORD2;
	float Alpha : TEXCOORD3;
};

struct PS2FB
{
	float4 Color : COLOR0;
	#if PR_LOG_DEPTH
		float Depth : DEPTH;
	#endif
};

VS2PS VS_RoadCompiled(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	float4 WorldPos = Input.Pos;
	WorldPos.y += 0.01;

	Output.HPos = mul(WorldPos, _WorldViewProj);
	Output.Pos = float4(Input.Pos.xyz, Output.HPos.w);

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Tex0 = float4(Input.Tex0, Input.Tex1);

	Output.LightTex.xy = Output.HPos.xy / Output.HPos.w;
	Output.LightTex.xy = (Output.LightTex.xy * 0.5) + 0.5;
	Output.LightTex.y = 1.0 - Output.LightTex.y;
	Output.LightTex.xy = Output.LightTex.xy * Output.HPos.w;
	Output.LightTex.zw = Output.HPos.zw;

	Output.Alpha = Input.Alpha;

	return Output;
}

PS2FB PS_RoadCompiled(VS2PS Input)
{
	PS2FB Output = (PS2FB)0.0;

	float4 LocalPos = Input.Pos;
	float ZFade = Ra_GetRoadZFade(LocalPos.xyz, _LocalEyePos.xyz, _FadeoutValues);
	float FogDistance = Ra_GetFogDistance(LocalPos, _LocalEyePos);

	float4 AccumLights = tex2Dproj(SampleLightMap, Input.LightTex);
	float3 TerrainSunColor = _SunColor.rgb * 2.0;
	float3 TerrainLights = ((TerrainSunColor * AccumLights.w) + AccumLights.rgb) * 2.0;

	float4 Detail0 = RDirectXTK_SRGBToLinearEst(tex2D(SampleDetailMap0, Input.Tex0.xy));
	float4 Detail1 = RDirectXTK_SRGBToLinearEst(tex2D(SampleDetailMap1, Input.Tex0.zw * 0.1));

	float4 OutputColor = 0.0;
	OutputColor.rgb = lerp(Detail1, Detail0, _TexBlendFactor);
	OutputColor.a = Detail0.a * saturate(ZFade * Input.Alpha);

	// On thermals no shadows
	if (Ra_IsTisActive())
	{
		TerrainLights = (TerrainSunColor + AccumLights.rgb) * 2.0;
		OutputColor.rgb *= TerrainLights;
		OutputColor.g = clamp(OutputColor.g, 0.0, 0.5);
	}
	else
	{
		OutputColor.rgb *= TerrainLights;
	}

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

	float4 WorldPos = Input.Pos;
	WorldPos.y += PR_ROAD_Y_BIAS;
	Output.HPos = mul(WorldPos, _WorldViewProj);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = Input.Pos.xyz;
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
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_ROAD, 1.0);
	#endif

	return Output;
}

technique roadcompiledFull
<
	int DetailLevel = DLHigh+DLNormal+DLLow+DLAbysmal;
	int Compatibility = CMPR300+CMPNV2X;
	int Declaration[] =
	{
		// StreamNo, DataType, Usage, UsageIdx
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_POSITION, 0 },
		{ 0, D3DDECLTYPE_FLOAT2, D3DDECLUSAGE_TEXCOORD, 0 },
		{ 0, D3DDECLTYPE_FLOAT2, D3DDECLUSAGE_TEXCOORD, 1 },
		// { 0, D3DDECLTYPE_FLOAT4, D3DDECLUSAGE_POSITION, 1 },
		{ 0, D3DDECLTYPE_FLOAT1, D3DDECLUSAGE_TEXCOORD, 2 },
		DECLARATION_END	// End macro
	};
	int TechniqueStates = D3DXFX_DONOTSAVESHADERSTATE;
>
{
	pass NV3X
	{
		DepthBias = PR_DEPTHBIAS_ROAD;
		SlopeScaleDepthBias = PR_SLOPESCALE_ROAD;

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
			AlphaTestEnable = TRUE;
			AlphaFunc = GREATER;
			AlphaRef = 0;
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = FALSE;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;

			VertexShader = compile vs_3_0 VS_RoadCompiled();
			PixelShader = compile ps_3_0 PS_RoadCompiled();
		#endif
	}

	pass DirectX9
	{
		DepthBias = PR_DEPTHBIAS_ROAD;
		SlopeScaleDepthBias = PR_SLOPESCALE_ROAD;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = FALSE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ZEnable = FALSE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			AlphaBlendEnable = FALSE;

			VertexShader = compile vs_3_0 VS_RoadCompiled();
			PixelShader = compile ps_3_0 PS_RoadCompiled();
		#endif
	}
}

float4 PS_RoadCompiled_LightingOnly(VS2PS Input) : COLOR0
{
	// float4 t0 = tex2D(sampler0, indata.Tex0AndZFade);
	// float4 t2 = tex2D(sampler2, indata.PosTex);

	// float4 final;
	// final.rgb = t2;
	// final.a = t0.a * indata.Tex0AndZFade.z;
	// return final;
	return 0.0;
}

technique roadcompiledLightingOnly
<
	int Declaration[] =
	{
		// StreamNo, DataType, Usage, UsageIdx
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_POSITION, 0 },
		{ 0, D3DDECLTYPE_FLOAT2, D3DDECLUSAGE_TEXCOORD, 0 },
		{ 0, D3DDECLTYPE_FLOAT2, D3DDECLUSAGE_TEXCOORD, 1 },
		{ 0, D3DDECLTYPE_FLOAT4, D3DDECLUSAGE_POSITION, 1 },
		DECLARATION_END // End macro
	};
>
{
	pass p0
	{
		// CullMode = NONE;
		// FillMode = WIREFRAME;
		DepthBias = PR_DEPTHBIAS_ROAD;
		SlopeScaleDepthBias = PR_SLOPESCALE_ROAD;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				AlphaBlendEnable = TRUE;
				SrcBlend = SRCALPHA;
				DestBlend = INVSRCALPHA;
				ZEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaFunc = GREATER;
			AlphaRef = 0;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;
			ZEnable = FALSE;

			VertexShader = compile vs_3_0 VS_RoadCompiled();
			PixelShader = compile ps_3_0 PS_RoadCompiled_LightingOnly();
		#endif
	}
}
