// =============================================================================
// File: severity_classifier.sv
// Description: Evaluates and classifies fault severity, ensuring critical-fault
//              invariants are preserved regardless of runtime configuration.
// =============================================================================
module severity_classifier
    import fault_recovery_pkg::*;
(
    input  logic [7:0]  fault_id_i,
    input  logic [1:0]  raw_severity_i,
    input  logic        is_repeated_i,
    output logic [1:0]  eff_severity_o,
    output logic        is_critical_o
);

    always_comb begin
        eff_severity_o = raw_severity_i;

        // Mandatory safety-critical fault IDs cannot be downgraded below CRITICAL
        case (fault_id_i)
            FLT_MTR_OVERCURRENT,
            FLT_BAT_OVERVOLT,
            FLT_BAT_OVERTEMP,
            FLT_BAT_OVERCURRENT: begin
                eff_severity_o = SEV_CRITICAL;
            end
            default: begin
                // Escalate repeated MAJOR faults? Keep raw_severity unless critical
                eff_severity_o = raw_severity_i;
            end
        endcase

        is_critical_o = (eff_severity_o == SEV_CRITICAL);
    end

endmodule
