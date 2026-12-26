// Codificador RGB -> Vídeo Compuesto (PAL/NTSC) para C64_MiSTer
// Compatible con composite_decoder.sv (Q2.21 volts, 1.0 = 1.0V)

module c64_composite_enc (
	input  wire               clk,      // CLK_VIDEO (clk64)
	input  wire               reset,
	input  wire               ce,       // Habilitación de muestra (ej. 1 cada 2 o 4 ciclos)
	input  wire               ntsc,     // 1 = NTSC, 0 = PAL

	input  wire         [7:0] r,
	input  wire         [7:0] g,
	input  wire         [7:0] b,
	input  wire               hs,       // hsync_out (activo alto)
	input  wire               vs,       // vsync_out (activo alto)
	input  wire               hb,       // hblank
	input  wire               vb,       // vblank

	output reg  signed [23:0] comp      // Q2.21 volts
);

// Niveles de voltaje en Q2.21 (1.0V = 2097152)
localparam signed [23:0] V_SYNC  = -24'sd600000;  // ~ -0.286V
localparam signed [23:0] V_BLANK =  24'sd0;       // 0.000V
localparam signed [23:0] V_BURST =  24'sd300000;  // ~ 0.143V pico

// Contador de fase de 3 bits (SPC = 8 muestras por ciclo de subportadora)
reg [2:0] ph = 3'd0;
reg       hs_d = 1'b0;
reg       line_odd = 1'b0;
reg [6:0] hpos = 7'd0;

// Matriz rápida RGB -> Y, I, Q (escala Q8 aproximada para Q2.21)
// Y  =  0.299*R + 0.587*G + 0.114*B
// I  =  0.596*R - 0.274*G - 0.322*B
// Q  =  0.211*R - 0.523*G + 0.312*B
wire signed [19:0] y_raw = (r * 12'd77)  + (g * 12'd150) + (b * 12'd29);
wire signed [19:0] i_raw = (r * 12'd153) - (g * 12'd70)  - (b * 12'd82);
wire signed [19:0] q_raw = (r * 12'd54)  - (g * 12'd134) + (b * 12'd80);

// Escalado a Q2.21 (~0.714V para blanco máximo)
wire signed [23:0] y_v = (y_raw <<< 4) - (y_raw <<< 1);
wire signed [23:0] i_v = (i_raw <<< 3);
wire signed [23:0] q_v = (ntsc || !line_odd) ? (q_raw <<< 3) : -(q_raw <<< 3);

// Seno y coseno de 8 puntos (valores -1, -0.7, 0, +0.7, +1 en Q8)
function automatic signed [9:0] sin8(input [2:0] p);
	case (p)
		3'd0: sin8 =  10'sd0;
		3'd1: sin8 =  10'sd181;
		3'd2: sin8 =  10'sd256;
		3'd3: sin8 =  10'sd181;
		3'd4: sin8 =  10'sd0;
		3'd5: sin8 = -10'sd181;
		3'd6: sin8 = -10'sd256;
		3'd7: sin8 = -10'sd181;
	endcase
endfunction

wire signed [9:0] s_val = sin8(ph);
wire signed [9:0] c_val = sin8(ph + 3'd2);

// Modulación QAM: C = I*sin + Q*cos
wire signed [33:0] chroma_m = (i_v * s_val) + (q_v * c_val);
wire signed [23:0] chroma_v = chroma_m[31:8];

// Colorburst en el back porch (ventana simple tras el flanco de subida de hs)
wire in_burst = (!hs && !vs && hb && (hpos >= 7'd4) && (hpos < 7'd36));
wire signed [23:0] burst_v = (V_BURST * s_val) >>> 8;

always @(posedge clk) begin
	if (reset) begin
		ph       <= 3'd0;
		hs_d     <= 1'b0;
		line_odd <= 1'b0;
		hpos     <= 7'd0;
		comp     <= 24'sd0;
	end else if (ce) begin
		hs_d <= hs;
		ph   <= ph + 3'd1;

		if (hs && !hs_d) begin
			hpos     <= 7'd0;
			line_odd <= ~line_odd;
			// En NTSC/PAL el burst mantiene referencia de fase
		end else if (~&hpos) begin
			hpos <= hpos + 7'd1;
		end

		if (hs || vs) begin
			comp <= V_SYNC;
		end else if (hb || vb) begin
			comp <= in_burst ? (V_BLANK + burst_v) : V_BLANK;
		end else begin
			comp <= y_v + chroma_v;
		end
	end
end

endmodule
