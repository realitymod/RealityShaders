#line 2 "SkyDome.fx"

/*
	This shader renders sky and skybox environments with specialized depth handling. It creates atmospheric effects, sky gradients, and celestial bodies while using normal depth calculation for distant geometry.
*/

#if _HEADERS_
	#include "RealityGraphics.fxh"
	#include "shared/RealityDepth.fxh"
	#include "shared/RealityDirectXTK.fxh"
	#include "shared/RealityPixel.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/shared/RealityDepth.fxh"
	#include "shaders/shared/RealityDirectXTK.fxh"
	#include "shaders/shared/RealityPixel.fxh"
#endif

float4x4 _ViewProjMatrix : WorldViewProjection;
float4 _TexOffset : TEXOFFSET;
float4 _TexOffset2 : TEXOFFSET2;

float4 _FlareParams : FLAREPARAMS;
float4 _UnderwaterFog : FogColor;

float2 _FadeOutDist : CLOUDSFADEOUTDIST;
float2 _CloudLerpFactors : CLOUDLERPFACTORS;

float _LightingBlend : LIGHTINGBLEND;
float3 _LightingColor : LIGHTINGCOLOR;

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

texture Tex0 : TEXLAYER0;
CREATE_SAMPLER(SampleTex0, Tex0, CLAMP)

texture Tex1 : TEXLAYER1;
CREATE_SAMPLER(SampleTex1, Tex1, WRAP)

texture Tex2 : TEXLAYER2;
CREATE_SAMPLER(SampleTex2, Tex2, WRAP)

struct APP2VS
{
	float4 Pos : POSITION;
	float4 BlendIndices : BLENDINDICES;
	float2 Tex0 : TEXCOORD0;
	float2 Tex1 : TEXCOORD1;
};

struct APP2VS_NoClouds
{
	float4 Pos : POSITION;
	float4 BlendIndices : BLENDINDICES;
	float2 Tex0 : TEXCOORD0;
};

float GetFadeOut(float3 Pos)
{
	float Dist = length(Pos);
	float FadeOut = 1.0 - saturate((Dist - _FadeOutDist.x) / _FadeOutDist.y);
	return saturate(FadeOut * (Pos.y > 0.0));
}

bool Ra_IsTisActive()
{
	return _UnderwaterFog.r == 0;
}

float4 ApplyTis(in out float4 Color)
{
	// TIS uses Green + Red channel to determine heat
	Color.r = 0.0;
	// Green = 1 means cold, Green = 0 hot. Invert channel so clouds (high green) become hot
	// Add constant to make everything colder
	Color.g = (1.0 - Color.g) + 0.5;
	return Color;
}

/*
	General SkyDome shaders
*/

struct VS2PS_SkyDome
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float4 Tex0 : TEXCOORD1; // .xy = SkyTex; .zw = CloudTex
};

VS2PS_SkyDome VS_SkyDome(APP2VS Input)
{
	VS2PS_SkyDome Output = (VS2PS_SkyDome)0.0;

	Output.HPos = mul(float4(Input.Pos.xyz, 1.0), _ViewProjMatrix);
	Output.Pos = Input.Pos;

	Output.Tex0.xy = Input.Tex0; // Sky coords
	Output.Tex0.zw = Input.Tex1.xy + _TexOffset.xy; // Cloud1 coords

	return Output;
}

RGraphics_PS2FB_NoDepth PS_SkyDome_UnderWater(VS2PS_SkyDome Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	if (Ra_IsTisActive())
	{
		Output.Color = 0;
	}
	else
	{
		Output.Color = _UnderwaterFog;
	}

	return Output;
}

RGraphics_PS2FB_NoDepth PS_SkyDome(VS2PS_SkyDome Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	float FadeOut = GetFadeOut(Input.Pos.xyz);
	float4 SkyDome = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0.xy));
	float4 Cloud1 = RDirectXTK_SRGBToLinearEst(RPixel_GetProceduralTiles(SampleTex1, Input.Tex0.zw, 1.0, true)) * FadeOut;

	Output.Color = float4(lerp(SkyDome.rgb, Cloud1.rgb, Cloud1.a), 1.0);

	// If thermals make it dark
	if (Ra_IsTisActive())
	{
		Output.Color = ApplyTis(Output.Color);
	}

	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);
	return Output;
}

RGraphics_PS2FB_NoDepth PS_SkyDome_Lit(VS2PS_SkyDome Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	float FadeOut = GetFadeOut(Input.Pos.xyz);
	float4 SkyDome = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0.xy));
	float4 Cloud1 = RDirectXTK_SRGBToLinearEst(RPixel_GetProceduralTiles(SampleTex1, Input.Tex0.zw, 1.0, true)) * FadeOut;
	SkyDome.rgb += _LightingColor.rgb * (SkyDome.a * _LightingBlend);

	Output.Color = float4(lerp(SkyDome.rgb, Cloud1.rgb, Cloud1.a), 1.0);

	// If thermals make it dark
	if (Ra_IsTisActive())
	{
		Output.Color = ApplyTis(Output.Color);
	}

	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);
	return Output;
}

/*
	SkyDome with two clouds shaders
*/

struct VS2PS_DualClouds
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float2 SkyTex : TEXCOORD1;
	float4 CloudTex : TEXCOORD2; // .xy = CloudTex0; .zw = CloudTex1
};

VS2PS_DualClouds VS_SkyDome_DualClouds(APP2VS Input)
{
	VS2PS_DualClouds Output = (VS2PS_DualClouds)0.0;

	Output.HPos = mul(float4(Input.Pos.xyz, 1.0), _ViewProjMatrix);
	Output.Pos = Input.Pos;

	Output.SkyTex = Input.Tex0;
	Output.CloudTex.xy = (Input.Tex1.xy + _TexOffset.xy);
	Output.CloudTex.zw = (Input.Tex1.xy + _TexOffset2.xy);

	return Output;
}

RGraphics_PS2FB_NoDepth PS_SkyDome_DualClouds(VS2PS_DualClouds Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	float FadeOut = GetFadeOut(Input.Pos.xyz);
	float4 SkyDome = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.SkyTex));
	float4 Cloud1 = RDirectXTK_SRGBToLinearEst(RPixel_GetProceduralTiles(SampleTex1, Input.CloudTex.xy, 1.0, true)) * _CloudLerpFactors.x;
	float4 Cloud2 = RDirectXTK_SRGBToLinearEst(RPixel_GetProceduralTiles(SampleTex2, Input.CloudTex.zw, 1.0, true)) * _CloudLerpFactors.y;
	float4 Temp = (Cloud1 + Cloud2) * FadeOut;

	Output.Color = lerp(SkyDome, Temp, Temp.a);

	// If thermals make it dark
	if (Ra_IsTisActive())
	{
		Output.Color = ApplyTis(Output.Color);
	}

	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);
	return Output;
}

/*
	SkyDome with no cloud shaders
*/

struct VS2PS_NoClouds
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float2 Tex0 : TEXCOORD1;
};

VS2PS_NoClouds VS_SkyDome_NoClouds(APP2VS_NoClouds Input)
{
	VS2PS_NoClouds Output = (VS2PS_NoClouds)0.0;

	float4 ScaledPos = float4(Input.Pos.xyz, 10.0); // plo: fix for artifacts on BFO.
	Output.HPos = mul(ScaledPos, _ViewProjMatrix);
	Output.Pos = Input.Pos;

	Output.Tex0 = Input.Tex0;

	return Output;
}

RGraphics_PS2FB_NoDepth PS_SkyDome_NoClouds(VS2PS_NoClouds Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	Output.Color = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0));

	// If thermals make it dark
	if (Ra_IsTisActive())
	{
		Output.Color = ApplyTis(Output.Color);
	}

	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);
	return Output;
}

RGraphics_PS2FB_NoDepth PS_SkyDome_NoClouds_Lit(VS2PS_NoClouds Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	float4 SkyDome = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0));
	SkyDome.rgb += _LightingColor.rgb * (SkyDome.a * _LightingBlend);

	Output.Color = SkyDome;

	// If thermals make it dark
	if (Ra_IsTisActive())
	{
		Output.Color = ApplyTis(Output.Color);
	}

	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);
	return Output;
}

/*
	SkyDome with Sun flare shaders
*/

VS2PS_NoClouds VS_SkyDome_SunFlare(APP2VS_NoClouds Input)
{
	VS2PS_NoClouds Output = (VS2PS_NoClouds)0.0;

	Output.HPos = mul(float4(Input.Pos.xyz, 1.0), _ViewProjMatrix);
	Output.Pos = Input.Pos;
	Output.Tex0 = Input.Tex0;

	return Output;
}

RGraphics_PS2FB_NoDepth PS_SkyDome_SunFlare(VS2PS_NoClouds Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	float4 SkyDome = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0));
	Output.Color = float4(SkyDome.rgb * _FlareParams[0], 1.0);

	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);
	return Output;
}

RGraphics_PS2FB_NoDepth PS_SkyDome_Flare_Occlude(VS2PS_NoClouds Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	float4 Value = tex2D(SampleTex0, Input.Tex0);

	Output.Color = float4(0.0, 1.0, 0.0, Value.a);

	return Output;
}

struct VS2PS_Debug
{
	float4 HPos : POSITION;
	#if PR_DEBUG_POSITION
		float3 DebugPos : TEXCOORD0;
	#elif PR_DEBUG_DEPTH
		float DebugDepth : TEXCOORD0;
	#endif
};

VS2PS_Debug VS_Debug(APP2VS Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

	Output.HPos = mul(float4(Input.Pos.xyz, 1.0), _ViewProjMatrix);

	#if PR_DEBUG_POSITION
		Output.DebugPos = Input.Pos.xyz;
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = Output.HPos.w + 1.0;
	#endif

	return Output;
}

RGraphics_PS2FB_NoDepth PS_Debug(VS2PS_Debug Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	#if PR_DEBUG_POSITION
		Output.Color = float4(Input.DebugPos, 1.0);
	#elif PR_DEBUG_DEPTH
		float DepthColor = RDepth_ApplyLogarithmicDepth(Input.DebugDepth);
		Output.Color = float4(DepthColor.xxx, 1.0);
	#elif PR_DEBUG_NORMALS
		Output.Color = float4(RGraphics_ConvertSNORMtoUNORM_FLT3(float3(0.0, 0.0, 1.0)), 1.0);
	#elif PR_DEBUG_OVERDRAW || PR_DEBUG_WIREFRAME
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_SKY, 1.0);
	#endif

	return Output;
}

#define GET_RENDERSTATES_SKY \
	ZEnable = TRUE; \
	ZFunc = PR_ZFUNC_WITHEQUAL; \
	ZWriteEnable = TRUE; \
	AlphaBlendEnable = FALSE;

technique SkyDomeUnderWater
{
	pass Sky
	{
		GET_RENDERSTATES_SKY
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
			VertexShader = compile vs_3_0 VS_SkyDome();
			PixelShader = compile ps_3_0 PS_SkyDome_UnderWater();
		#endif
	}
}

technique SkyDomeNV3x
{
	pass Sky
	{
		GET_RENDERSTATES_SKY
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
			VertexShader = compile vs_3_0 VS_SkyDome();
			PixelShader = compile ps_3_0 PS_SkyDome();
		#endif
	}
}

technique SkyDomeNV3xLit
{
	pass Sky
	{
		GET_RENDERSTATES_SKY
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
			VertexShader = compile vs_3_0 VS_SkyDome();
			PixelShader = compile ps_3_0 PS_SkyDome_Lit();
		#endif
	}
}

technique SkyDomeNV3xDualClouds
{
	pass Sky
	{
		GET_RENDERSTATES_SKY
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
			VertexShader = compile vs_3_0 VS_SkyDome_DualClouds();
			PixelShader = compile ps_3_0 PS_SkyDome_DualClouds();
		#endif
	}
}

technique SkyDomeNV3xNoClouds
{
	pass Sky
	{
		GET_RENDERSTATES_SKY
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
			VertexShader = compile vs_3_0 VS_SkyDome_NoClouds();
			PixelShader = compile ps_3_0 PS_SkyDome_NoClouds();
		#endif
	}
}

technique SkyDomeNV3xNoCloudsLit
{
	pass Sky
	{
		GET_RENDERSTATES_SKY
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
			VertexShader = compile vs_3_0 VS_SkyDome_NoClouds();
			PixelShader = compile ps_3_0 PS_SkyDome_NoClouds_Lit();
		#endif
	}
}

technique SkyDomeSunFlare
{
	pass Sky
	{
		CullMode = NONE;
		// ColorWriteEnable = 0;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = FALSE;
				ZFunc = ALWAYS;
				ZWriteEnable = FALSE;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ZEnable = FALSE;
			ZFunc = ALWAYS;
			ZWriteEnable = FALSE;
			AlphaBlendEnable = TRUE;
			SrcBlend = ONE;
			DestBlend = ONE;

			VertexShader = compile vs_3_0 VS_SkyDome_SunFlare();
			PixelShader = compile ps_3_0 PS_SkyDome_SunFlare();
		#endif
	}
}

technique SkyDomeFlareOccludeCheck
{
	pass Sky
	{
		CullMode = NONE;
		ColorWriteEnable = 0;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = ALWAYS;
				ZWriteEnable = FALSE;
				AlphaBlendEnable = TRUE;
				SrcBlend = SRCALPHA;
				DestBlend = INVSRCALPHA;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaRef = 50; // 255
			AlphaFunc = GREATER; // LESS
			ZEnable = TRUE;
			ZFunc = ALWAYS;
			ZWriteEnable = FALSE;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;

			VertexShader = compile vs_3_0 VS_SkyDome_SunFlare();
			PixelShader = compile ps_3_0 PS_SkyDome_Flare_Occlude();
		#endif
	}
}

technique SkyDomeFlareOcclude
{
	pass Sky
	{
		CullMode = NONE;
		ColorWriteEnable = 0;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_NOEQUAL;
				ZWriteEnable = FALSE;
				AlphaBlendEnable = TRUE;
				SrcBlend = SRCALPHA;
				DestBlend = INVSRCALPHA;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaRef = 50; // 255
			AlphaFunc = GREATER; // LESS
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_NOEQUAL;
			ZWriteEnable = FALSE;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;

			VertexShader = compile vs_3_0 VS_SkyDome_SunFlare();
			PixelShader = compile ps_3_0 PS_SkyDome_Flare_Occlude();
		#endif
	}
}
