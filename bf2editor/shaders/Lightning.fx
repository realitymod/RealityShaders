#line 2 "Lightning.fx"

/*
	Renders lightning effects and electrical discharges.
*/

#if _HEADERS_
	#include "RealityGraphics.fxh"
	#include "shared/RealityDepth.fxh"
	#include "shared/RealityDirectXTK.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/shared/RealityDepth.fxh"
	#include "shaders/shared/RealityDirectXTK.fxh"
#endif

/*
	[Attributes from app]
*/

float4x4 _WorldViewProj : WORLDVIEWPROJ;
float4 _LightningColor: LIGHTNINGCOLOR = { 1.0, 1.0, 1.0, 1.0 };

/*
	[Textures and samplers]
*/

texture Tex0 : TEXTURE;
sampler SampleLightning = sampler_state
{
	Texture = (Tex0);
	MinFilter = LINEAR;
	MagFilter = LINEAR;
	MipFilter = LINEAR;
	AddressU = CLAMP;
	AddressV = CLAMP;
};

struct APP2VS
{
	float3 Pos: POSITION;
	float2 TexCoords: TEXCOORD0;
	float4 Color : COLOR;
};

struct VS2PS
{
	float4 HPos: POSITION;
	float3 Tex0 : TEXCOORD0;
	float4 Color : TEXCOORD1;
};

struct PS2FB
{
	float4 Color : COLOR0;
	#if PR_LOG_DEPTH
		float Depth : DEPTH;
	#endif
};

VS2PS VS_Lightning(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	Output.HPos = mul(float4(Input.Pos, 1.0), _WorldViewProj);
	Output.Tex0.xy = Input.TexCoords;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Tex0.z = Output.HPos.w + 1.0;
	#endif

	Output.Color = saturate(Input.Color);

	return Output;
}

PS2FB PS_Lightning(VS2PS Input)
{
	PS2FB Output = (PS2FB)0.0;

	float4 ColorTex = RDirectXTK_SRGBToLinearEst(tex2D(SampleLightning, Input.Tex0.xy));

	Output.Color = ColorTex * _LightningColor;
	Output.Color.a *= Input.Color.a;
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Tex0.z);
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

	Output.HPos = mul(float4(Input.Pos, 1.0), _WorldViewProj);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = Input.Pos;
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
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_LIGHT, 1.0);
	#endif

	return Output;
}

technique Lightning
{
	pass p0
	{
		CullMode = NONE;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = TRUE;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = TRUE;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = ONE;

			VertexShader = compile vs_3_0 VS_Lightning();
			PixelShader = compile ps_3_0 PS_Lightning();
		#endif
	}
}
