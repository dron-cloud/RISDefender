#pragma once

#include "oru_weight_udp_client.hpp"
#include "types.hpp"

#include <array>
#include <complex>
#include <cstdint>
#include <optional>
#include <limits>
#include <string>
#include <vector>

namespace oranris {

struct Vec3 { double x{},y{},z{}; };

struct PerRisDefenseConfig {
    double fc_hz{28e9};
    double propagation_speed{299792458.0};
    Vec3 oru{0,0,12};
    Vec3 authorized_ris{20,8,6};
    std::vector<Vec3> untrusted_ris{{21.650635,12.5,7},{30,-15,9}};
    std::size_t oru_rows{8},oru_columns{8};
    std::size_t num_beams{16};
    std::uint8_t oru_phase_bits{5};
    std::uint8_t ris_phase_bits{2};
    std::size_t ris_elements{400};
    std::size_t strategy_count{8};
    double minimum_anchor_weight{0.55};
    double maximum_authorized_ris_weight{1.0};
    double minimum_null_strength{0.20};
    double maximum_null_strength{1.0};
    std::size_t shortlist_size{12};
    int selection_repetitions{5};
    int validation_repetitions{5};
    int maximum_refinement_sweeps{4};
    int reoptimization_period_reports{25};
    std::uint32_t attack_start_sequence{51};
    std::uint32_t attack_stop_sequence{450};
    std::uint16_t initial_serving_beam{8}; // zero-based, 4 deg for 16-beam codebook
    double rho{1e-3};
    double epsilon{1e-12};
    double maximum_serving_loss_db{2.0};
    double maximum_authorized_ris_loss_db{2.0};
    double maximum_untrusted_gain_db{-25.0};
    double minimum_per_ris_reduction_db{3.0};
    double minimum_validated_improvement_db{0.03};
    double lambda_l{0.75};
    double lambda_m{0.50};
    double lambda_c{0.04};
};

PerRisDefenseConfig load_per_ris_config(const std::string& path);

struct PerRisCommand {
    std::array<std::complex<double>,kOruElements> weights{};
    std::array<std::uint8_t,kOruElements> oru_phase_index{};
    std::array<std::uint8_t,kRisElements> ris_phase_index{};
    std::uint16_t source_beam{};
    int strategy_index{-1};
    bool projected{};
    std::string reason;
};

struct PerRisCandidateMetrics {
    bool valid{};
    std::uint16_t beam{};
    int strategy{-1};
    bool projected{};
    double score{};
    double serving_loss_db{};
    double authorized_loss_db{};
    double worst_margin_db{};
    std::vector<double> serving_untrusted_gain_db;
    std::vector<double> candidate_untrusted_gain_db;
    std::vector<double> reduction_db;
    std::vector<double> margin_db;
};

struct PerRisStepResult {
    bool send_command{};
    bool accepted{};
    PerRisCommand command{};
    std::string state;
    std::string message;
    std::size_t feasible_count{};
    std::size_t shortlist_count{};
    PerRisCandidateMetrics candidate_metrics{};
    double selection_mean_db{std::numeric_limits<double>::quiet_NaN()};
    double validation_serving_mean_db{std::numeric_limits<double>::quiet_NaN()};
    double validation_candidate_mean_db{std::numeric_limits<double>::quiet_NaN()};
    double validated_improvement_db{std::numeric_limits<double>::quiet_NaN()};
};

class DeterministicPerRisDefense {
public:
    explicit DeterministicPerRisDefense(PerRisDefenseConfig cfg);

    PerRisStepResult on_measurement(const KpmReport& kpm);
    const PerRisCommand& serving_command() const noexcept { return serving_; }
    std::size_t candidate_count() const noexcept { return candidates_.size(); }
    void set_nominal_serving_command(
        const std::array<std::uint8_t,kOruElements>& oru_phase_index,
        const std::array<std::uint8_t,kRisElements>& ris_phase_index,
        std::uint16_t source_beam);

private:
    struct Candidate {
        std::uint16_t beam{};
        int strategy{};
        bool projected{};
        std::array<std::complex<double>,kOruElements> weights{};
        std::array<std::uint8_t,kOruElements> phases{};
        double score{};
        double serving_loss_db{};
        double authorized_loss_db{};
        double worst_margin_db{};
        std::vector<double> serving_untrusted_gain_db;
        std::vector<double> candidate_untrusted_gain_db;
        std::vector<double> reduction_db;
        std::vector<double> margin_db;
        std::array<std::uint8_t,kRisElements> ris_phases{};
    };
    enum class State { Idle, ProbeSelection, ValidateServing, ValidateCandidate, Hold };

    PerRisDefenseConfig cfg_;
    std::vector<std::array<std::complex<double>,kOruElements>> codebook_;
    std::array<std::complex<double>,kOruElements> a_l_{};
    std::vector<std::array<std::complex<double>,kOruElements>> a_m_;
    std::vector<Candidate> candidates_;
    std::vector<Candidate> shortlist_;
    PerRisCommand nominal_serving_{};
    PerRisCommand serving_{};
    Candidate selected_{};
    State state_{State::Idle};
    std::size_t active_candidate_{};
    int repetition_count_{};
    int hold_count_{};
    double accumulator_{};
    std::vector<double> selection_means_;
    double validation_serving_mean_{};
    bool bootstrap_sent_{};
    bool attack_was_active_{};
    std::size_t last_feasible_count_{};

    void build_geometry();
    void build_candidates();
    std::vector<Candidate> feasible_shortlist();
    PerRisCommand candidate_command(const Candidate&) const;
    PerRisStepResult send_candidate(std::size_t,const std::string&);
    PerRisStepResult send_serving(const std::string&);
    PerRisStepResult send_selected(const std::string&);
    PerRisCandidateMetrics metrics_of(const Candidate&) const;
    void attach_common(PerRisStepResult&) const;
    void reset_cycle();
};

}  // namespace oranris
