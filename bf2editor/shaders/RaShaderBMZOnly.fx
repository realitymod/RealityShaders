#line 2 "RaShaderBMZOnly.fx"

/*
	This is a Z-only shader for bundled mesh (dynamic, non-human objects), which only writes to the depth buffer.
*/

#if _HEADERS_
	#include "RealityGraphics.fxh"
	#include "shared/RealityDepth.fxh"
	#include "RaCommon.fxh"
	#include "RaDefines.fx"
	#include "RaShaderBM.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/shared/RealityDepth.fxh"
	#include "shaders/RaCommon.fxh"
	#include "shaders/RaDefines.fx"
	#include "shaders/RaShaderBM.fxh"
#endif

string reqVertexElement[] =
{
	"PositionPacked",
	"NormalPacked8",
	"Bone4Idcs",
	"TBasePacked2D"
};

string GlobalParameters[] =
{
	"ViewProjection",
};

string InstanceParameters[] =
{
	"World",
	"AlphaBlendEnable",
	"DepthWrite",
	"CullMode",
	"AlphaTest",
	"AlphaTestRef",
	"GeomBones",
	"PosUnpack",
	"TexUnpack",
	"NormalUnpack"
};

#define NUM_LIGHTS 1
#define NUM_TEXSETS 1
#define TexBasePackedInd 0

struct APP2VS
{
	float4 Pos : POSITION;
	float3 Normal : NORMAL;
	float4 BlendIndices : BLENDINDICES;
	float2 TexDiffuse : TEXCOORD0;
	float2 TexUVRotCenter : TEXCOORD1;
	float3 Tan : TANGENT;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
};

struct PS2FB
{
	float4 Color : COLOR0;
	#if PR_LOG_DEPTH
		float Depth : DEPTH;
	#endif
};

float4x3 GetSkinnedWorldMatrix(APP2VS Input)
{
	int4 IndexVector = D3DCOLORtoUBYTE4(Input.BlendIndices);
	int IndexArray[4] = (int[4])IndexVector;
	return GeomBones[IndexArray[0]];
}

float4 GetWorldPos(APP2VS Input)
{
	float4 UnpackedPos = Input.Pos * PosUnpack;
	return float4(mul(UnpackedPos, GetSkinnedWorldMatrix(Input)), 1.0);
}

VS2PS VS_BM_ZOnly(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	Output.HPos = mul(GetWorldPos(Input), ViewProjection); // Output HPOS
	Output.Pos = Output.HPos;

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif
	
	return Output;
}

PS2FB PS_BM_ZOnly(VS2PS Input)
{
	PS2FB Output = (PS2FB)0.0;
	Output.Color = 0.0;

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

	float4 WorldPos = Ra_GetWorldPos(Input);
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
		float3 UnpackedNormal = Input.Normal * NormalUnpack.x + NormalUnpack.y;
		Output.DebugNormal.xyz = mul(UnpackedNormal, (float3x3)GetSkinnedWorldMatrix(Input));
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
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_BUNDLEDMESH, 1.0);
	#endif

	return Output;
}

technique Variable
{
	pass p0
	{
		CullMode = CCW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				AlphaBlendEnable = FALSE;
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = TRUE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = FALSE;
			AlphaBlendEnable = FALSE;
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = TRUE;
			ColorWriteEnable = 0;

			VertexShader = compile vs_3_0 VS_BM_ZOnly();
			PixelShader = compile ps_3_0 PS_BM_ZOnly();
		#endif
	}
}
