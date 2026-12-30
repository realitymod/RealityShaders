#line 2 "RaShaderDefault.fx"

/*
	This basic shader outputs a solid color and serves as a fallback or default rendering shader. It handles simple vertex transformation and applies a fixed color output with depth writing support.
*/

#if _HEADERS_
	#include "RealityGraphics.fxh"
	#include "shared/RealityDepth.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/shared/RealityDepth.fxh"
#endif

float4x4 World;
float4x4 ViewProjection;
int textureFactor = 0xffAFFFaF;
bool alphaBlendEnable = false;

string reqVertexElement[] =
{
	"Position"
};

string InstanceParameters[] =
{
	"World",
	"ViewProjection"
};

struct APP2VS
{
	float3 Pos : POSITION0;
};

struct VS2PS
{
	float4 HPos : POSITION0;
	float4 Pos : TEXCOORD0;
};

struct PS2FB
{
	float4 Color : COLOR0;
	#if PR_LOG_DEPTH
		float Depth : DEPTH;
	#endif
};

VS2PS VS_Default(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;
	
	Output.HPos = mul(float4(Input.Pos.xyz, 1.0), mul(World, ViewProjection));
	Output.Pos = Output.HPos;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	return Output;
}

PS2FB PS_Default(VS2PS Input)
{
	PS2FB Output = (PS2FB)0.0;

	Output.Color = float4(0.9, 0.4, 0.8, 1.0);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
};

struct VS2PS_Debug
{
	float4 HPos : POSITION0;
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

	float4 WorldPos = mul(float4(Input.Pos.xyz, 1.0), World);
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
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_DEFAULT, 1.0);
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
		AlphaTestEnable = FALSE;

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
			AlphaBlendEnable = (alphaBlendEnable);
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;

			VertexShader = compile vs_3_0 VS_Default();
			PixelShader = compile ps_3_0 PS_Default();
		#endif
	}
}
