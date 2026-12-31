#line 2 "Rain.fx"

/*
	This shader renders rain effects with dynamic particle systems and environmental interactions. It handles rain droplet rendering, splash effects, and integration with the scene's lighting and fog systems.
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

float4x4 _WorldViewProj : WORLDVIEWPROJ;
float4 _CellPositions[32] : CELLPOSITIONS;
float4 _Deviations[16] : DEVIATIONGROUPS;
float4 _ParticleColor: PARTICLECOLOR;
float4 _CameraPos : CAMERAPOS;
float3 _FadeOutRange : FADEOUTRANGE;
float3 _FadeOutDelta : FADEOUTDELTA;
float3 _PointScale : POINTSCALE;
float _ParticleSize : PARTICLESIZE;
float _MaxParticleSize : PARTICLEMAXSIZE;

texture Tex0 : TEXTURE;
sampler SampleTex0 = sampler_state
{
	Texture = (Tex0);
	MinFilter = LINEAR;
	MagFilter = LINEAR;
	MipFilter = LINEAR;
	AddressU = CLAMP;
	AddressV = CLAMP;
};

struct APP2PS
{
	float3 Pos: POSITION;
	float4 Data : COLOR0;
	float2 Tex0 : TEXCOORD0;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float3 Tex0 : TEXCOORD0;
	float4 Color : TEXCOORD1;
	float PointSize : PSIZE;
};

VS2PS VS_Point(APP2PS Input)
{
	VS2PS Output = (VS2PS)0.0;

	float3 CellPos = _CellPositions[Input.Data.x];
	float3 Deviation = _Deviations[Input.Data.y];
	float3 ParticlePos = Input.Pos + CellPos + Deviation;

	float3 CamDelta = abs(_CameraPos.xyz - ParticlePos.xyz);
	float CamDist = length(CamDelta);
	CamDelta = (CamDelta - _FadeOutRange) / _FadeOutDelta;
	float Alpha = 1.0 - length(saturate(CamDelta));

	Output.HPos = mul(float4(ParticlePos, 1.0), _WorldViewProj);
	Output.Tex0.xy = Input.Tex0;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Tex0.z = Output.HPos.w + 1.0;
	#endif

	Output.Color = saturate(float4(_ParticleColor.rgb, _ParticleColor.a * Alpha));
	Output.PointSize = min(_ParticleSize * rsqrt(_PointScale[0] + _PointScale[1] * CamDist), _MaxParticleSize);

	return Output;
}

RGraphics_PS2FB PS_Point(VS2PS Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	float4 ColorTex = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0.xy));

	Output.Color = ColorTex  * Input.Color;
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

VS2PS_Debug VS_Debug(APP2PS Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

	float3 CellPos = _CellPositions[Input.Data.x].xyz;
	float3 ParticlePos = Input.Pos + CellPos;
	Output.HPos = mul(float4(ParticlePos, 1.0), _WorldViewProj);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = ParticlePos;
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
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_PARTICLE, 1.0);
	#endif

	return Output;
}

technique Point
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
				ZWriteEnable = FALSE;
				AlphaBlendEnable = TRUE;
				SrcBlend = SRCALPHA;
				DestBlend = ONE;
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
			DestBlend = ONE;

			VertexShader = compile vs_3_0 VS_Point();
			PixelShader = compile ps_3_0 PS_Point();
		#endif
	}
}

/*
	Line Technique
*/

struct VS2PS_Line
{
	float4 HPos : POSITION;
	float3 Tex0 : TEXCOORD0;
	float4 Color : TEXCOORD1;
};

VS2PS_Line VS_Line(APP2PS Input)
{
	VS2PS_Line Output = (VS2PS_Line)0.0;

	float3 CellPos = _CellPositions[Input.Data.x];
	float3 ParticlePos = Input.Pos + CellPos;

	float3 CamDelta = abs(_CameraPos.xyz - ParticlePos.xyz);
	CamDelta = (CamDelta - _FadeOutRange) / _FadeOutDelta;
	float Alpha = 1.0 - length(saturate(CamDelta));

	Output.Color = saturate(float4(_ParticleColor.rgb, _ParticleColor.a * Alpha));
	Output.HPos = mul(float4(ParticlePos, 1.0), _WorldViewProj);
	Output.Tex0.xy = Input.Tex0;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Tex0.z = Output.HPos.w + 1.0;
	#endif

	return Output;
}

RGraphics_PS2FB PS_Line(VS2PS_Line Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	Output.Color = Input.Color;

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Tex0.z);
	#endif

	return Output;
}

technique Line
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
				ZWriteEnable = FALSE;
				AlphaBlendEnable = TRUE;
				SrcBlend = SRCALPHA;
				DestBlend = ONE;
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
			DestBlend = ONE;

			VertexShader = compile vs_3_0 VS_Line();
			PixelShader = compile ps_3_0 PS_Line();
		#endif
	}
}

/*
	Debug Cell Technique
*/

struct VS2PS_Cell
{
	float4 HPos: POSITION;
	float3 Tex0 : TEXCOORD0;
	float4 Color : TEXCOORD1;
};

VS2PS_Cell VS_Cells(APP2PS Input)
{
	VS2PS_Cell Output = (VS2PS_Cell)0.0;

	float3 CellPos = _CellPositions[Input.Data.x];
	float3 ParticlePos = Input.Pos + CellPos;

	Output.Color = saturate(_ParticleColor);
	Output.HPos = mul(float4(ParticlePos, 1.0), _WorldViewProj);
	Output.Tex0.xy = Input.Tex0;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Tex0.z = Output.HPos.w + 1.0;
	#endif

	return Output;
}

RGraphics_PS2FB PS_Cells(VS2PS_Cell Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	Output.Color = Input.Color;

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Tex0.z);
	#endif

	return Output;
}

technique Cells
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
				ZWriteEnable = FALSE;
				AlphaBlendEnable = TRUE;
				SrcBlend = SrcAlpha;
				DestBlend = ONE;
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
			SrcBlend = SrcAlpha;
			DestBlend = ONE;

			VertexShader = compile vs_3_0 VS_Cells();
			PixelShader = compile ps_3_0 PS_Cells();
		#endif
	}
}
