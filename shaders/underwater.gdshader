shader_type canvas_item;
uniform float wet = 0.0;
void fragment(){
 vec2 uv=UV;
 uv.x+=sin(floor(UV.y/ (TEXTURE_PIXEL_SIZE.y*12.0))*TEXTURE_PIXEL_SIZE.y*12.0*38.0+TIME*1.8)*TEXTURE_PIXEL_SIZE.x*1.5*wet;
 vec4 scene=texture(TEXTURE,uv);
 scene.rgb=mix(scene.rgb,vec3(0.0745,0.3294,0.4118),0.1255*wet);
 float edge=smoothstep(0.28,0.7,length(UV-vec2(0.5)));
 scene.rgb=mix(scene.rgb,vec3(0.035,0.216,0.263),edge*0.53*wet);
 COLOR=scene;
}
