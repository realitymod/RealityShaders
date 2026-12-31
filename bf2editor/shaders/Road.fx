#line 2 "Road.fx"

/*
	This shader renders editable roads in the editor. It handles road geometry rendering with texture blending and alpha transparency for editor-specific road visualization and manipulation.
*/

#if _HEADERS_
	#include "RealityGraphics.fxh"
	#include "shared/RealityDirectXTK.fxh"
	#include "RaCommon.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/shared/RealityDirectXTK.fxh"
	#include "shaders/RaCommon.fxh"
#endif

float4x4 _WorldViewProj : WorldViewProjection;
float4 _ViewPos : ViewPos;
float4 _DiffuseColor : DiffuseColor;
float _BlendFactor : BlendFactor;
float _Material : Material;

float4 _RoadFogColor : FogColor;

texture DetailTex0 : TEXLAYER0;
texture DetailTex1 : TEXLAYER1;

sampler SampleDetailTex0 = sampler_state
{
	Texture = (DetailTex0);
	AddressU = CLAMP;
	AddressV = WRAP;
	MinFilter = LINEAR;
	MagFilter = LINEAR;
	MipFilter = LINEAR;
};

sampler SampleDetailTex1 = sampler_state
{
	Texture = (DetailTex1);
	AddressU = WRAP;
	AddressV = WRAP;
	MinFilter = LINEAR;
	MagFilter = LINEAR;
	MipFilter = LINEAR;
};

struct PS2FB
{
	float4 Color : COLOR0;
	#if PR_LOG_DEPTH
		float Depth : DEPTH;
	#endif
};

struct APP2VS_RoadEditable
{
	float4 Pos : POSITION;
	float2 Tex0 : TEXCOORD0;
	float2 Tex1 : TEXCOORD1;
	float Alpha : TEXCOORD2;
};

struct VS2PS_RoadEditable
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float4 Tex0 : TEXCOORD1; // .xy = Tex0; .zw = Tex1;
	float Alpha : TEXCOORD2;
};

VS2PS_RoadEditable VS_RoadEditable(APP2VS_RoadEditable Input)
{
	VS2PS_RoadEditable Output = (VS2PS_RoadEditable)0.0;

	Input.Pos.y += 0.01;
	Output.HPos = mul(Input.Pos, _WorldViewProj);

	Output.Pos = Output.HPos;

	// Output depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	Output.Tex0 = float4(Input.Tex0, Input.Tex1);
	Output.Alpha = Input.Alpha;

	return Output;
}

PS2FB PS_RoadEditable(VS2PS_RoadEditable Input)
{
	PS2FB Output = (PS2FB)0.0;
	float FogDistance = Ra_GetFogDistance(Input.Pos, 0.0);

	float4 ColorMap0 = RDirectXTK_SRGBToLinearEst(tex2D(SampleDetailTex0, Input.Tex0.xy));
	float4 ColorMap1 = RDirectXTK_SRGBToLinearEst(tex2D(SampleDetailTex1, Input.Tex0.zw));

	float4 OutputColor = 0.0;
	OutputColor.rgb = lerp(ColorMap1.rgb, ColorMap0.rgb, saturate(_BlendFactor));
	OutputColor.a = ColorMap0.a * Input.Alpha;

	Output.Color = OutputColor;
	Output.Color = lerp(_RoadFogColor, Output.Color, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

struct APP2VS_DrawMaterial
{
	float4 Pos : POSITION;
	float2 Tex0 : TEXCOORD0;
	float2 Tex1 : TEXCOORD1;
};

struct VS2PS_DrawMaterial
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
};

VS2PS_DrawMaterial VS_RoadEditable_DrawMaterial(APP2VS_DrawMaterial Input)
{
	VS2PS_DrawMaterial Output = (VS2PS_DrawMaterial)0;

	Output.HPos = mul(Input.Pos, _WorldViewProj);
	Output.Pos = Output.HPos;

	// Output depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	return Output;
}

PS2FB PS_RoadEditable_DrawMaterial(VS2PS_DrawMaterial Input)
{
	PS2FB Output = (PS2FB)0.0;
	float FogDistance = Ra_GetFogDistance(Input.Pos, 0.0);

	Output.Color = float4((float3)_Material, 1.0);
	Output.Color = lerp(_RoadFogColor, Output.Color, Ra_GetFogValue(FogDistance));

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

VS2PS_Debug VS_Debug(APP2VS_RoadEditable Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

	Input.Pos.y += 0.01;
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

VS2PS_Debug VS_Debug_DrawMaterial(APP2VS_DrawMaterial Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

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

technique roadeditable
<
	int DetailLevel = DLHigh+DLNormal+DLLow+DLAbysmal;
	int Compatibility = CMPR300+CMPNV2X;
	int Declaration[] =
	{
		// StreamNo, DataType, Usage, UsageIdx
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_POSITION, 0 },
		// { 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_NORMAL, 0 },
		{ 0, D3DDECLTYPE_FLOAT2, D3DDECLUSAGE_TEXCOORD, 0 },
		{ 0, D3DDECLTYPE_FLOAT2, D3DDECLUSAGE_TEXCOORD, 1 },
		{ 0, D3DDECLTYPE_FLOAT1, D3DDECLUSAGE_TEXCOORD, 2 },
		DECLARATION_END // End macro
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
				ZEnable = TRUE;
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
			ZWriteEnable = FALSE;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;

			VertexShader = compile vs_3_0 VS_RoadEditable();
			PixelShader = compile ps_3_0 PS_RoadEditable();
		#endif
	}

	pass p1 // draw material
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
				ZWriteEnable = FALSE;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug_DrawMaterial();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaFunc = GREATER;
			AlphaRef = 0;
			ZEnable = TRUE;
			ZWriteEnable = FALSE;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;

			VertexShader = compile vs_3_0 VS_RoadEditable_DrawMaterial();
			PixelShader = compile ps_3_0 PS_RoadEditable_DrawMaterial();
		#endif
	}
}

/*
	Draws the road from above into an off-screen texture. The editor reads the texture back and raises the terrain to it. RoadEditable.cpp in EditorRendDX9.dll drives this pass.

	INPUTS:

		The editor writes these with SetVertexShaderConstantF(), after BeginPass(). Min, Max, and Size (Max - Min) describe the road's bounding box.

			c0 = (Min.x, Min.z, 0.1, 2.0) // .w is unused
			c1 = (2.0 / Size.x, 2.0 / Size.z, 0.0, 1.0)
			c2 = (Min.y, 1.0 / Size.y, 0.0, 1.0) // .zw is unused
			v0 = road vertex; it is a FLOAT3, so D3D9 fills in v0.w = 1.0

	MATH:

		1. Position: fit the bounding box, seen from above, to the texture. Clip space runs from -1 to 1.

			HPos.x = (Pos.x - Min.x) * (2.0 / Size.x) - 1.0    | Min.x -> -1, Max.x -> 1
			HPos.y = (Pos.z - Min.z) * (2.0 / Size.z) - 1.0    | Min.z -> -1, Max.z -> 1
			HPos.z = (1.0 - 0.1) * 1.0 = 0.9                   | Constant, just needs to be within 0 to 1
			HPos.w = 1.0                                       | No perspective

		2. Color: store the height as a fraction of the bounding box.

			Color.rgb = (Pos.y - Min.y) * (1.0 / Size.y)       | Min.y -> 0, Max.y -> 1
			Color.a = 0.0                                      | Marks the texel as "road"

		3. Readback (CPU): the editor clears the texture to 0xFFFF0000 (Alpha = 255), draws the road, then shrinks the texture to the terrain's grid. It skips every texel with Alpha != 0. For the others, it reads Green:

			Height = (Green / 255.0) * Size.y + Min.y - 0.1    | Clamped to 0 to 65535

		The - 0.1 puts the terrain just below the road. Green has 8 bits, so heights come in steps of Size.y / 255.0. A road that climbs 50 units has steps of ~0.2 units.

	EXAMPLE:

		Min = (100, 20, 300), Size = (200, 50, 400), Pos = (150, 30, 500)

			HPos.x = (150 - 100) * (2 / 200) - 1 = -0.5
			HPos.y = (500 - 300) * (2 / 400) - 1 = 0.0
			Color.g = (30 - 20) * (1 / 50) = 0.2 // Stored as 51
			Height = (51 / 255) * 50 + 20 - 0.1 = 29.9

	WHY ASSEMBLY:

		The editor passes its values by register number (c0, c1, c2), not by parameter name.

		- Assembly reads exactly those registers. D3DX does not add, move, or precompute anything.
		- HLSL needs globals bound with register(c0) to register(c2). D3DX then treats them as effect parameters with their own stored values. The editor never sets those values, so they stay 0.
		- D3DX can move constant-only math out of the shader and run it on the CPU (a "preshader"). A preshader reads the stored zeros, not the registers.

			Example: if -c1.w is precomputed, HPos.x loses its - 1.0 and the road shifts by half the texture.

		- This fails silently. The HLSL compiles and draws, but the terrain does not follow the road.

		HLSL would be safe if the editor set the values by name (ID3DXEffect::SetVector) or compiled this effect with D3DXSHADER_NO_PRESHADER. Both need changes to the editor's DLLs, not to this file.

		NOTE: The HLSL version of this pass did not raise the terrain; this version does. The preshader is the likely cause, but it was not confirmed on compiled output. The render states below were added in the same fix, so keep them too.
*/

technique projectroad
<
	int Declaration[] =
	{
		// StreamNo, DataType, Usage, UsageIdx
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_POSITION, 0 },
		DECLARATION_END // End macro
	};
>
{
	pass p0
	{
		CullMode = NONE;
		FillMode = SOLID;
		ZEnable = FALSE;
		StencilEnable = FALSE;
		AlphaBlendEnable = FALSE;
		AlphaTestEnable = FALSE; // This pass outputs Alpha = 0, so a leaked alpha test discards the whole road
		FogEnable = FALSE;
		ColorWriteEnable = RED|GREEN|BLUE|ALPHA;

		VertexShader = asm
		{
			vs_3_0

			dcl_position0 v0
			dcl_position0 o0
			dcl_texcoord0 o1

			// Position: bounding box to clip space
			add r0.xyz, v0.xzww, -c0.xyzz // (Pos.x - Min.x, Pos.z - Min.z, 1.0 - 0.1)
			mul r0.xyz, r0.xyzz, c1.xyww // .xy = 0 to 2; .z = 0.9
			add o0.x, r0.x, -c1.w // 0 to 2 -> -1 to 1
			add o0.y, r0.y, -c1.w // 0 to 2 -> -1 to 1
			mov o0.z, r0.z // 0.9
			mov o0.w, c1.w // 1.0

			// Color: height as 0 to 1
			add r1, v0.y, -c2.x // Pos.y - Min.y
			mul o1.xyz, r1, c2.y // / Size.y
			mov o1.w, c1.z // 0.0, marks the texel as road
		};

		PixelShader = asm
		{
			ps_3_0

			dcl_texcoord0 v0

			mov_sat oC0, v0 // Write the height, clamped to 0 to 1
		};
	}
}
