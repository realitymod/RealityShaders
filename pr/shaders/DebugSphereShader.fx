#line 2 "DebugSphereShader.fx"

/*
	Debug shader for rendering sphere shapes.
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

float4x4 _WorldViewProj : WorldViewProjection;
float4x4 _World : World;

string Category = "Effects\\Lighting";

float4 _LightDir = { 1.0, 0.0, 0.0, 1.0 };
float4 _LightDiffuse = { 1.0, 1.0, 1.0, 1.0 };
float4 _MaterialAmbient : MATERIALAMBIENT = { 0.5, 0.5, 0.5, 1.0 };
float4 _MaterialDiffuse : MATERIALDIFFUSE = { 1.0, 1.0, 1.0, 1.0 };

texture BaseTex : TEXLAYER0
<
	string File = "aniso2.dds";
	string TextureType = "2D";
>;

sampler2D SampleBaseTex = sampler_state
{
	Texture = (BaseTex);
	MinFilter = LINEAR;
	MagFilter = LINEAR;
	MipFilter = LINEAR;
};

struct APP2VS
{
	float4 Pos : POSITION;
	float3 Normal : NORMAL;
	float2 TexCoord0 : TEXCOORD0;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float3 Tex0 : TEXCOORD0;
	float4 Diffuse : TEXCOORD1;
};

/*
	Debug basic shaders
*/

float3 Diffuse(float3 Normal)
{
	// Clamped N.L
	return saturate(dot(Normal, _LightDir.xyz));
}

VS2PS VS_Debug_Basic(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	float3 Pos = mul(Input.Pos, _World);
	Output.HPos = mul(float4(Pos.xyz, 1.0), _WorldViewProj);
	Output.Tex0.xy = Input.TexCoord0;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Tex0.z = Output.HPos.w + 1.0;
	#endif

	// Lighting. Shade (Ambient + etc.)
	Output.Diffuse.xyz = _MaterialAmbient.xyz + Diffuse(Input.Normal) * _MaterialDiffuse.xyz;
	Output.Diffuse.w = 1.0;

	return Output;
}

RGraphics_PS2FB PS_Debug_Basic(VS2PS Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	float4 BaseTex = RDirectXTK_SRGBToLinearEst(tex2D(SampleBaseTex, Input.Tex0.xy));
	Output.Color = BaseTex * Input.Diffuse;
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Tex0.z);
	#endif

	return Output;
}

RGraphics_PS2FB PS_Debug_Marked(VS2PS Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	float4 BaseTex = RDirectXTK_SRGBToLinearEst(tex2D(SampleBaseTex, Input.Tex0.xy));
	Output.Color = (BaseTex * Input.Diffuse) + float4(1.0, 0.0, 0.0, 0.0);
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Tex0.z);
	#endif

	return Output;
}

technique t0_States < bool Restore = false; >
{
	pass BeginStates
	{
		CullMode = NONE;
	}

	pass EndStates
	{
		CullMode = CCW;
	}
}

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

	float3 Pos = mul(Input.Pos, _World);
	Output.HPos = mul(float4(Pos.xyz, 1.0), _WorldViewProj);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = Pos;
		#if PR_LOG_DEPTH
			Output.DebugPos.w = LogDepth;
		#endif
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = LogDepth;
	#elif PR_DEBUG_NORMALS
		Output.DebugNormal.xyz = mul(Input.Normal, (float3x3)_World);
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
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_DEBUG, 1.0);
	#endif

	return Output;
}

technique t0
<
	int Declaration[] =
	{
		// StreamNo, DataType, Usage, UsageIdx
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_POSITION, 0 },
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_NORMAL, 0 },
		{ 0, D3DDECLTYPE_FLOAT2, D3DDECLUSAGE_TEXCOORD, 0 },
		DECLARATION_END	// End macro
	};

>
{
	pass p0
	{
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			VertexShader = compile vs_3_0 VS_Debug_Basic();
			PixelShader = compile ps_3_0 PS_Debug_Basic();
		#endif
	}
}

technique marked
<
	int DetailLevel = DLHigh+DLNormal+DLLow+DLAbysmal;
	int Compatibility = CMPR300+CMPNV2X;
	int Declaration[] =
	{
		// StreamNo, DataType, Usage, UsageIdx
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_POSITION, 0 },
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_NORMAL, 0 },
		{ 0, D3DDECLTYPE_FLOAT2, D3DDECLUSAGE_TEXCOORD, 0 },
		DECLARATION_END	// End macro
	};
>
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
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaBlendEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Debug_Basic();
			PixelShader = compile ps_3_0 PS_Debug_Marked();
		#endif
	}
}

/*
	Debug lightsource shaders
*/

VS2PS VS_Debug_LightSource(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	float4 Pos;
	Pos.xyz = mul(Input.Pos, _World);
	Pos.w = 1.0;
	Output.HPos = mul(Pos, _WorldViewProj);
	Output.Tex0 = 0.0;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Tex0.z = Output.HPos.w + 1.0;
	#endif

	// Lighting. Shade (Ambient + etc.)
	Output.Diffuse.rgb = _MaterialDiffuse.xyz;
	Output.Diffuse.a = _MaterialDiffuse.w;

	return Output;
}

RGraphics_PS2FB PS_Debug_LightSource(VS2PS Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	Output.Color = Input.Diffuse;
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Tex0.z);
	#endif

	return Output;
}

technique lightsource
<
	int Declaration[] =
	{
		// StreamNo, DataType, Usage, UsageIdx
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_POSITION, 0 },
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_NORMAL, 0 },
		DECLARATION_END	// End macro
	};
>
{
	pass p0
	{
		CullMode = NONE;
		ColorWriteEnable = 0;


		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				AlphaBlendEnable = FALSE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = TRUE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaBlendEnable = FALSE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = TRUE;

			VertexShader = compile vs_3_0 VS_Debug_LightSource();
			PixelShader = compile ps_3_0 PS_Debug_LightSource();
		#endif
	}

	pass p1
	{
		ColorWriteEnable = Red|Blue|Green|Alpha;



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
				ZFunc = EQUAL;
				ZWriteEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;
			ZFunc = EQUAL;
			ZWriteEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Debug_LightSource();
			PixelShader = compile ps_3_0 PS_Debug_LightSource();
		#endif
	}
}

technique editor
<
	int Declaration[] =
	{
		// StreamNo, DataType, Usage, UsageIdx
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_POSITION, 0 },
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_NORMAL, 0 },
		DECLARATION_END	// End macro
	};
>
{
	pass p0
	{
		CullMode = NONE;
		ColorWriteEnable = 0;


		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				AlphaBlendEnable = FALSE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = TRUE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaBlendEnable = FALSE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = TRUE;

			VertexShader = compile vs_3_0 VS_Debug_LightSource();
			PixelShader = compile ps_3_0 PS_Debug_LightSource();
		#endif
	}

	pass p1
	{
		ColorWriteEnable = Red|Blue|Green|Alpha;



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
				ZFunc = EQUAL;
				ZWriteEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;
			ZFunc = EQUAL;
			ZWriteEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Debug_LightSource();
			PixelShader = compile ps_3_0 PS_Debug_LightSource();
		#endif
	}
}

technique EditorDebug
{
	pass p0
	{
		CullMode = NONE;

		ShadeMode = FLAT;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#else
					FillMode = SOLID;
				#endif
				AlphaBlendEnable = TRUE;
				SrcBlend = SRCALPHA;
				DestBlend = INVSRCALPHA;
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = TRUE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			FillMode = SOLID;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = TRUE;

			VertexShader = compile vs_3_0 VS_Debug_LightSource();
			PixelShader = compile ps_3_0 PS_Debug_LightSource();
		#endif
	}
}
