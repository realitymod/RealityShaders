#line 2 "DebugD3DXMeshShapeShader.fx"

/*
	Debug shader for rendering D3DX mesh shapes.
*/

#if _HEADERS_
	#include "RealityGraphics.fxh"
	#include "shared/RealityDirectXTK.fxh"
	#include "shared/RealityDepth.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/shared/RealityDirectXTK.fxh"
	#include "shaders/shared/RealityDepth.fxh"
#endif

float4x4 _WorldViewProj : WorldViewProjection;
float4x4 _World : World;

string Category = "Effects\\Lighting";

texture Tex0 : TEXLAYER0;
sampler SampleTex0 = sampler_state
{
	Texture = (Tex0);
	MinFilter = ANISOTROPIC;
	MagFilter = ANISOTROPIC;
	MipFilter = LINEAR;
	AddressU = WRAP;
	AddressV = WRAP;
	MaxAnisotropy = PR_MAX_ANISOTROPY;
};

float _TextureScale : TEXTURESCALE;

float4 _LightDir = { 1.0, 0.0, 0.0, 1.0 }; // Light Direction
float4 _MaterialAmbient : MATERIALAMBIENT = { 0.5, 0.5, 0.5, 1.0 };
float4 _MaterialDiffuse : MATERIALDIFFUSE = { 1.0, 1.0, 1.0, 1.0 };

// float4 _Alpha : BLENDALPHA = { 1.0, 1.0, 1.0, 1.0 };

float4 _ConeSkinValues : CONESKINVALUES;

struct APP2VS
{
	float4 Pos : POSITION;
	float3 Normal : NORMAL;
	float4 Color : COLOR;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
};

/*
	Basic debug shaders
*/

struct VS2PS_Basic
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float3 Normal : TEXCOORD1;
};

VS2PS_Basic VS_Debug_Basic(APP2VS Input)
{
	VS2PS_Basic Output = (VS2PS_Basic)0.0;

	float3 Pos = mul(Input.Pos, _World);
	Output.HPos = mul(float4(Pos.xyz, 1.0), _WorldViewProj);
	Output.Pos = Output.HPos;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Normal = Input.Normal;

	return Output;
}

VS2PS VS_Debug_Cone(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	float2 RadScale = lerp(_ConeSkinValues.x, _ConeSkinValues.y, Input.Pos.z + 0.5);
	float4 WorldPos = mul(Input.Pos * float4(RadScale, 1.0, 1.0), _World);

	Output.HPos = mul(WorldPos, _WorldViewProj);
	Output.Pos = Output.HPos;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	return Output;
}

RGraphics_PS2FB PS_Debug_Basic_1(VS2PS_Basic Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	float3 Normal = normalize(Input.Normal);

	float4 Ambient = _MaterialAmbient;
	float HalfNL = RDirectXTK_GetHalfNL(Normal, _LightDir.xyz);
	float3 OutputColor = Ambient.rgb + (HalfNL * _MaterialDiffuse.rgb);

	Output.Color = float4(OutputColor, Ambient.a);
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

RGraphics_PS2FB PS_Debug_Basic_2(VS2PS_Basic Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	Output.Color = float4(_MaterialAmbient.rgb, 0.3);
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

RGraphics_PS2FB PS_Debug_Object(VS2PS Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	Output.Color = _MaterialAmbient;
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
		float4 DebugNormal : TEXCOORD0;
	#endif
};

VS2PS_Debug VS_Debug(APP2VS Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

	float3 WorldPos = mul(Input.Pos, _World).xyz;
	Output.HPos = mul(float4(WorldPos, 1.0), _WorldViewProj);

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
	int DetailLevel = DLHigh+DLNormal+DLLow+DLAbysmal;
	int Compatibility = CMPR300+CMPNV2X;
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
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;

			VertexShader = compile vs_3_0 VS_Debug_Basic();
			PixelShader = compile ps_3_0 PS_Debug_Basic_1();
		#endif
	}
}

/*
	Debug occluder shaders
*/

VS2PS VS_Debug_Occluder(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	float4 WorldPos = mul(Input.Pos, _World);
	Output.HPos = mul(WorldPos, _WorldViewProj);
	Output.Pos = Output.HPos;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	return Output;
}

RGraphics_PS2FB PS_Debug_Occluder(VS2PS Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	Output.Color = float4(1.0, 0.5, 0.5, 0.5);
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

technique occluder
<
	int DetailLevel = DLHigh+DLNormal+DLLow+DLAbysmal;
	int Compatibility = CMPR300+CMPNV2X;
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
				ZWriteEnable = TRUE;
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;
			ZWriteEnable = TRUE;
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;

			VertexShader = compile vs_3_0 VS_Debug_Occluder();
			PixelShader = compile ps_3_0 PS_Debug_Occluder();
		#endif
	}
}

/*
	Debug editor shaders
*/

RGraphics_PS2FB PS_Debug_Editor(VS2PS Input, uniform float AmbientColorFactor = 1.0)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	Output.Color = float4(_MaterialAmbient.rgb * AmbientColorFactor, _MaterialAmbient.a);
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

technique EditorDebug
<
	int DetailLevel = DLHigh+DLNormal+DLLow+DLAbysmal;
	int Compatibility = CMPR300+CMPNV2X;
>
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
				ZWriteEnable = 1;
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			FillMode = SOLID;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;
			ZWriteEnable = 1;
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;

			VertexShader = compile vs_3_0 VS_Debug_Cone();
			PixelShader = compile ps_3_0 PS_Debug_Editor();
		#endif
	}

	pass p1
	{
		CullMode = CW;

		FillMode = WIREFRAME;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;

			VertexShader = compile vs_3_0 VS_Debug_Cone();
			PixelShader = compile ps_3_0 PS_Debug_Editor(0.5);
		#endif
	}
}

/*
	Debug occluder shaders
*/

struct VS2PS_CollisionMesh
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float3 Normal : TEXCOORD1;
};

VS2PS_CollisionMesh VS_Debug_CollisionMesh(APP2VS Input)
{
	VS2PS_CollisionMesh Output = (VS2PS_CollisionMesh)0.0;

	float3 Pos = mul(Input.Pos, _World);
	Output.HPos = mul(float4(Pos.xyz, 1.0), _WorldViewProj);
	Output.Pos = Output.HPos;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Normal = Input.Normal;

	return Output;
}

RGraphics_PS2FB PS_Debug_CollisionMesh(VS2PS_CollisionMesh Input, uniform float MaterialFactor = 1.0)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	float3 Normal = normalize(Input.Normal);
	float3 LightDir = normalize(float3(-1.0, -1.0, 1.0));

	float HalfNL = RDirectXTK_GetHalfNL(Normal, LightDir);
	float3 Ambient = (_MaterialAmbient.rgb * MaterialFactor) + 0.1;
	float3 Diffuse = HalfNL * (_MaterialDiffuse.rgb * MaterialFactor);

	Output.Color = float4(Ambient + Diffuse, 0.8);
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

technique collisionMesh
<
	int DetailLevel = DLHigh+DLNormal+DLLow+DLAbysmal;
	int Compatibility = CMPR300+CMPNV2X;
>
{
	pass p0
	{
		CullMode = NONE;
		ShadeMode = FLAT;

		DepthBias = PR_DEPTHBIAS_DEBUG;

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
				AlphaBlendEnable = TRUE;
				SrcBlend = SRCALPHA;
				DestBlend = INVSRCALPHA;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = TRUE;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;

			VertexShader = compile vs_3_0 VS_Debug_CollisionMesh();
			PixelShader = compile ps_3_0 PS_Debug_CollisionMesh();
		#endif
	}

	pass p1
	{
		DepthBias = PR_DEPTHBIAS_DEBUG;

		FillMode = WIREFRAME;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = TRUE;
				AlphaBlendEnable = TRUE;
				SrcBlend = SRCALPHA;
				DestBlend = INVSRCALPHA;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = TRUE;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;

			VertexShader = compile vs_3_0 VS_Debug_CollisionMesh();
			PixelShader = compile ps_3_0 PS_Debug_CollisionMesh(0.5);
		#endif
	}

	pass p2
	{
		FillMode = SOLID;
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
		DECLARATION_END	// End macro
	};
>
{
	pass p0
	{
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
				ZFunc = PR_ZFUNC_WITHEQUAL;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;
			ZFunc = PR_ZFUNC_WITHEQUAL;

			VertexShader = compile vs_3_0 VS_Debug_Basic();
			PixelShader = compile ps_3_0 PS_Debug_Basic_1();
		#endif
	}
}

technique gamePlayObject
<
	int DetailLevel = DLHigh+DLNormal+DLLow+DLAbysmal;
	int Compatibility = CMPR300+CMPNV2X;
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
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;

			VertexShader = compile vs_3_0 VS_Debug_Basic();
			PixelShader = compile ps_3_0 PS_Debug_Basic_2();
		#endif
	}
}

technique bounding
<
	int DetailLevel = DLHigh+DLNormal+DLLow+DLAbysmal;
	int Compatibility = CMPR300+CMPNV2X;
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
		FillMode = WIREFRAME;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				AlphaBlendEnable = FALSE;
				SrcBlend = SRCALPHA;
				DestBlend = INVSRCALPHA;
				ZWriteEnable = 0;
				ZEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaBlendEnable = FALSE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;
			ZWriteEnable = 0;
			ZEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Debug_Basic();
			PixelShader = compile ps_3_0 PS_Debug_Basic_2();
		#endif
	}
}

/*
	Debug grid shaders
*/

struct VS2PS_Grid
{
	float4 HPos : POSITION;
	float3 Tex0 : TEXCOORD0;
	float3 Normal : TEXCOORD1;
};

VS2PS_Grid VS_Debug_Grid(APP2VS Input)
{
	VS2PS_Grid Output = (VS2PS_Grid)0.0;

	float3 Pos = mul(Input.Pos, _World);
	Output.HPos = mul(float4(Pos.xyz, 1.0), _WorldViewProj);
	Output.Tex0.xy = RGraphics_ConvertSNORMtoUNORM_FLT2(Input.Pos.xz);
	Output.Tex0.xy *= _TextureScale;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Tex0.z = Output.HPos.w + 1.0;
	#endif

	Output.Normal = Input.Normal;

	return Output;
}

RGraphics_PS2FB PS_Debug_Grid(VS2PS_Grid Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	float3 Normal = normalize(Input.Normal);

	float HalfNL = RDirectXTK_GetHalfNL(Normal, _LightDir.xyz);
	float3 Lighting = _MaterialAmbient.rgb + (HalfNL * _MaterialDiffuse.rgb);

	float4 Tex = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0, Input.Tex0.xy));
	// float4 OutputColor = float4(Tex.rgb * Lighting, _MaterialDiffuse.a);
	float4 OutputColor = float4(Tex.rgb * Lighting, 1.0 - Tex.b);

	Output.Color = OutputColor;
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Tex0.z);
	#endif

	return Output;
}

technique grid
<
	int DetailLevel = DLHigh+DLNormal+DLLow+DLAbysmal;
	int Compatibility = CMPR300+CMPNV2X;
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
				ZFunc = PR_ZFUNC_WITHEQUAL;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;
			ZFunc = PR_ZFUNC_WITHEQUAL;

			VertexShader = compile vs_3_0 VS_Debug_Grid();
			PixelShader = compile ps_3_0 PS_Debug_Grid();
		#endif
	}
}

/*
	Debug SpotLight shaders
*/

VS2PS VS_Debug_SpotLight(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	float4 Pos = Input.Pos;
	Pos.z += 0.5;
	float2 RadScale = lerp(_ConeSkinValues.x, _ConeSkinValues.y, Pos.z);
	Pos.xy *= RadScale;
	Pos = mul(Pos, _World);

	Output.HPos = mul(Pos, _WorldViewProj);
	Output.Pos = Output.HPos;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	return Output;
}

technique spotlight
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

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ColorWriteEnable = 0;

			VertexShader = compile vs_3_0 VS_Debug_SpotLight();
			PixelShader = compile ps_3_0 PS_Debug_Object();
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

			VertexShader = compile vs_3_0 VS_Debug_SpotLight();
			PixelShader = compile ps_3_0 PS_Debug_Object();
		#endif
	}
}

/*
	Debug PivotBox shaders
*/

VS2PS VS_Debug_PivotBox(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	float4 Pos = mul(Input.Pos, _World);
	Output.HPos = mul(Pos, _WorldViewProj);
	Output.Pos = Output.HPos;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	return Output;
}

technique pivotBox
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
				ZWriteEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;
			ZEnable = FALSE;
			ZWriteEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Debug_PivotBox();
			PixelShader = compile ps_3_0 PS_Debug_Object();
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

			VertexShader = compile vs_3_0 VS_Debug_PivotBox();
			PixelShader = compile ps_3_0 PS_Debug_Object();
		#endif
	}
}

technique pivot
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
				ZWriteEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;
			ZEnable = FALSE;
			ZWriteEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Debug_Cone();
			PixelShader = compile ps_3_0 PS_Debug_Object();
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

			VertexShader = compile vs_3_0 VS_Debug_Cone();
			PixelShader = compile ps_3_0 PS_Debug_Object();
		#endif
	}
}

/*
	Debug frustum shaders
*/

struct APP2VS_Frustum
{
	float4 Pos : POSITION;
	float4 Color : COLOR;
};

struct VS2PS_Frustum
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float4 Color : TEXCOORD1;
};

VS2PS_Frustum VS_Debug_Frustum(APP2VS_Frustum Input)
{
	VS2PS_Frustum Output = (VS2PS_Frustum)0.0;

	Output.HPos = mul(Input.Pos, _WorldViewProj);
	Output.Pos = Output.HPos;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Color = Input.Color;

	return Output;
}

RGraphics_PS2FB PS_Debug_Frustum(VS2PS_Frustum Input, uniform float AlphaValue)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	Output.Color = float4(Input.Color.rgb, Input.Color.a * AlphaValue);
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

struct VS2PS_Debug_Frustum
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

VS2PS_Debug_Frustum VS_Debug_Frustum_Debug(APP2VS_Frustum Input)
{
	VS2PS_Debug_Frustum Output = (VS2PS_Debug_Frustum)0.0;

	Output.HPos = mul(Input.Pos, _WorldViewProj);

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

RGraphics_PS2FB PS_Debug_Frustum_Debug(VS2PS_Debug_Frustum Input)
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
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_DEBUG, 1.0);
	#endif

	return Output;
}

technique wirefrustum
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
				#else
					FillMode = SOLID;
				#endif
				AlphaBlendEnable = TRUE;
				SrcBlend = SRCALPHA;
				DestBlend = ONE;
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_INVERSE_NOEQUAL;
				ZWriteEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_Frustum_Debug();
			PixelShader = compile ps_3_0 PS_Debug_Frustum_Debug();
		#else
			FillMode = SOLID;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = ONE;
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_INVERSE_NOEQUAL;
			ZWriteEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Debug_Frustum();
			PixelShader = compile ps_3_0 PS_Debug_Frustum(0.025);
		#endif
	}

	pass p1
	{
		CullMode = NONE;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#else
					FillMode = SOLID;
				#endif
				AlphaBlendEnable = FALSE;
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_Frustum_Debug();
			PixelShader = compile ps_3_0 PS_Debug_Frustum_Debug();
		#else
			FillMode = SOLID;
			AlphaBlendEnable = FALSE;
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Debug_Frustum();
			PixelShader = compile ps_3_0 PS_Debug_Frustum(1.0);
		#endif
	}
}

technique solidfrustum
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
				#else
					FillMode = SOLID;
				#endif
				AlphaBlendEnable = TRUE;
				SrcBlend = SRCALPHA;
				DestBlend = ONE;
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_INVERSE_NOEQUAL;
				ZWriteEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_Frustum_Debug();
			PixelShader = compile ps_3_0 PS_Debug_Frustum_Debug();
		#else
			FillMode = SOLID;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = ONE;
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_INVERSE_NOEQUAL;
			ZWriteEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Debug_Frustum();
			PixelShader = compile ps_3_0 PS_Debug_Frustum(0.25);
		#endif
	}

	pass p1
	{
		CullMode = NONE;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#else
					FillMode = SOLID;
				#endif
				AlphaBlendEnable = FALSE;
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_Frustum_Debug();
			PixelShader = compile ps_3_0 PS_Debug_Frustum_Debug();
		#else
			FillMode = SOLID;
			AlphaBlendEnable = FALSE;
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Debug_Frustum();
			PixelShader = compile ps_3_0 PS_Debug_Frustum(1.0);
		#endif
	}
}

technique projectorfrustum
{
	pass p0
	{
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				AlphaBlendEnable = TRUE;
				SrcBlend = SRCALPHA;
				DestBlend = ONE;
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_Frustum_Debug();
			PixelShader = compile ps_3_0 PS_Debug_Frustum_Debug();
		#else
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = ONE;
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Debug_Frustum();
			PixelShader = compile ps_3_0 PS_Debug_Frustum(1.0);
		#endif
	}
}
