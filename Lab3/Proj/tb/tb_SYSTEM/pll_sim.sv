`timescale 1ns / 1ps

// Modelo del PLL solo para simular, en Quartus se usa el IP real (quartus/pll.qip)
module pll (
    input  logic refclk,
    input  logic rst,

    output logic outclk_0,
    output logic outclk_1,
    output logic locked
);

    initial outclk_0 = 1'b0;
    initial outclk_1 = 1'b0;
    always #4.5 outclk_0 = ~outclk_0;   // ~111 MHz
    always #100 outclk_1 = ~outclk_1;   // 5 MHz

    always_ff @(posedge refclk or posedge rst) begin
        if (rst == 1'b1)
            locked <= 1'b0;
        else
            locked <= 1'b1;
    end

endmodule
