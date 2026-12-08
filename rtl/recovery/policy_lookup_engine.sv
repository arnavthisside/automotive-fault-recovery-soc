// =============================================================================
// File: policy_lookup_engine.sv
// Description: Looks up recovery policy from committed severity policy bank
//              and optional per-fault override table. Enforces critical lock.
// =============================================================================
module policy_lookup_engine
    import fault_recovery_pkg::*;
(
    input  logic [7:0]   fault_id_i,
    input  logic [1:0]   severity_i,
    input  logic [31:0]  sev_policy_i [4],
    input  logic [31:0]  fault_ovr_policy_i,
    input  logic         fault_ovr_en_i,
    output policy_entry_t policy_o
);

    logic [31:0] raw_word;
    policy_entry_t crit_policy;

    always_comb begin
        raw_word    = 32'd0;
        crit_policy = policy_entry_t'(DEFAULT_POLICY_CRITICAL);

        if (severity_i == SEV_CRITICAL) begin
            // Mandatory critical safeguard cannot be overridden
            policy_o = crit_policy;
        end else if (fault_ovr_en_i) begin
            raw_word = fault_ovr_policy_i;
            policy_o = policy_entry_t'(raw_word);
        end else begin
            raw_word = sev_policy_i[severity_i];
            policy_o = policy_entry_t'(raw_word);
        end
    end

endmodule
