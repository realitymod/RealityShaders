#line 2 "RaShader2DifDet.fx"

/*
	This shader renders an object with two diffuse maps and a detail map. It implements multi-texture blending techniques for complex material representation, combining base textures with detail textures for enhanced surface realism.
*/

#if _HEADERS_
	#include "RealityGraphics.fxh"
	#include "RaCommon.fxh"
	#include "shared/RealityDepth.fxh"
	#include "shared/RealityDirectXTK.fxh"
	#include "shared/RealityPixel.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/RaCommon.fxh"
	#include "shaders/shared/RealityDepth.fxh"
	#include "shaders/shared/RealityDirectXTK.fxh"
	#include "shaders/shared/RealityPixel.fxh"
#endif

#define LIGHT_ADD float3(0.5, 0.5, 0.5)
bool AlphaBlendEnable = true;
Light Lights[1];

texture DiffuseMap;
sampler SampleDiffuseMap = sampler_state
{
	Texture = (DiffuseMap);
	MipFilter = LINEAR;
	MinFilter = LINEAR;
	MagFilter = LINEAR;
	AddressU = WRAP;
	AddressV = WRAP;
};

texture DetailMap;
sampler SampleDetailMap = sampler_state
{
	Texture = (DetailMap);
	MipFilter = LINEAR;
	MinFilter = LINEAR;
	MagFilter = LINEAR;
	AddressU = WRAP;
	AddressV = WRAP;
};

string GlobalParameters[] =
{
	"FogRange",
	"ViewProjection"
};

string TemplateParameters[] =
{
	"DiffuseMap",
	"DetailMap",
};

string InstanceParameters[] =
{
	"World",
	"Transparency",
	"AlphaBlendEnable",
	"Lights"
};

// INPUTS TO THE VERTEX SHADER FROM THE APP
string reqVertexElement[] =
{
 	"Position",
 	"Normal",
 	"TBase2D",
 	"TDetail2D",
};

struct APP2VS
{
	float3 Pos : POSITION0;
	float3 Normal : NORMAL;
	float2 Tex0 : TEXCOORD0;
	float2 Tex1 : TEXCOORD1;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float3 Normal : TEXCOORD2;
	float4 Tex : TEXCOORD3; // .xy = Tex0; .zw = Tex1;
};

struct PS2FB
{
	float4 Color : COLOR0;
	#if PR_LOG_DEPTH
		float Depth : DEPTH;
	#endif
};

VS2PS VS_Basic(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	Output.HPos = mul(float4(Input.Pos.xyz, 1.0), mul(World, ViewProjection));

	// World-space data
	Output.Pos.xyz = Ra_GetWorldPos(Input.Pos.xyz);
	Output.Normal = mul(Input.Normal, (float3x3)World);
	Output.Tex = float4(Input.Tex0, Input.Tex1);

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	return Output;
}

PS2FB PS_Basic(VS2PS Input)
{

	PS2FB Output = (PS2FB)0.0;

	float3 WorldNormal = normalize(Input.Normal);
	float4 DiffuseMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleDetailMap, Input.Tex.xy));
	float4 DetailMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleDetailMap, Input.Tex.zw));

	float HalfNL = RDirectXTK_GetHalfNL(WorldNormal, -Lights[0].dir);
	float3 Diffuse = (Lights[0].color.rgb * HalfNL) + LIGHT_ADD;

	Output.Color.rgb = (DiffuseMap.rgb * DetailMap.rgb) * Diffuse;
	Output.Color.a = DiffuseMap.a;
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

	float3 WorldPos = Ra_GetWorldPos(Input.Pos.xyz);
	Output.HPos = mul(float4(Input.Pos.xyz, 1.0), mul(World, ViewProjection));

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
		Output.DebugNormal.xyz = mul(Input.Normal, (float3x3)World);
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
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_STATICMESH, 1.0);
	#endif

	return Output;
}

technique defaultTechnique
{
	pass P0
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
				AlphaBlendEnable = (AlphaBlendEnable);
				SrcBlend = SRCALPHA;
				DestBlend = INVSRCALPHA;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaBlendEnable = (AlphaBlendEnable);
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;
			VertexShader = compile vs_3_0 VS_Basic();
			PixelShader = compile ps_3_0 PS_Basic();
		#endif
	}
}