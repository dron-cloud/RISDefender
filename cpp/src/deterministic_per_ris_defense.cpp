#include "deterministic_per_ris_defense.hpp"

#include <algorithm>
#include <cmath>
#include <fstream>
#include <iomanip>
#include <limits>
#include <sstream>
#include <stdexcept>

namespace oranris {
namespace {
constexpr double pi=3.14159265358979323846;
using W=std::array<std::complex<double>,kOruElements>;

std::string trim(std::string s) {
    const auto first=s.find_first_not_of(" \t\r\n");
    if(first==std::string::npos) return {};
    const auto last=s.find_last_not_of(" \t\r\n");
    return s.substr(first,last-first+1);
}
Vec3 parse_vec3(const std::string& text) {
    std::stringstream ss(text); std::string token; double v[3]{}; int i=0;
    while(std::getline(ss,token,',')&&i<3) v[i++]=std::stod(trim(token));
    if(i!=3) throw std::runtime_error("expected x,y,z vector: "+text);
    return {v[0],v[1],v[2]};
}
std::pair<double,double> azel(const Vec3& from,const Vec3& to) {
    const double dx=to.x-from.x,dy=to.y-from.y,dz=to.z-from.z;
    const double horizontal=std::hypot(dx,dy);
    return {std::atan2(dy,dx),std::atan2(dz,horizontal)};
}
W steering(std::size_t rows,std::size_t cols,double wavelength,
           double az,double el) {
    if(rows*cols!=kOruElements) throw std::runtime_error("O-RU must contain 64 elements");
    W a{};
    const double d=wavelength/2.0;
    const double k=2*pi/wavelength;

    // Match MATLAB phased.URA(Size=[rows cols],ArrayNormal="x") exactly.
    // For ArrayNormal="x", elements lie in the y-z plane. MATLAB indexes
    // top-to-bottom within the leftmost column, then proceeds column-by-column
    // from left to right. Thus rows are along z (positive z at the top) and
    // columns are along y (negative y at the left). The phased.SteeringVector
    // convention gives exp(+j*k*r.u) for these centered element positions.
    std::size_t n{};
    for(std::size_t c=0;c<cols;++c) {
        const double y=(static_cast<double>(c)-(cols-1)/2.0)*d;
        for(std::size_t r=0;r<rows;++r) {
            const double z=((rows-1)/2.0-static_cast<double>(r))*d;
            const double phase=k*(y*std::cos(el)*std::sin(az)+z*std::sin(el));
            a[n++]=std::exp(std::complex<double>(0,phase))/std::sqrt(double(kOruElements));
        }
    }
    return a;
}
std::complex<double> dot_h(const W& a,const W& b) {
    std::complex<double> v{}; for(std::size_t i=0;i<kOruElements;++i) v+=std::conj(a[i])*b[i];
    return v;
}
double norm2(const W& w) { double v{}; for(auto x:w)v+=std::norm(x); return v; }
std::uint8_t quantize_phase(double phase,std::uint8_t bits) {
    const int states=1<<bits; double wrapped=std::fmod(phase,2*pi); if(wrapped<0)wrapped+=2*pi;
    int q=static_cast<int>(std::llround(wrapped/(2*pi)*states))%states;
    return static_cast<std::uint8_t>(q);
}
W from_phases(const std::array<std::uint8_t,kOruElements>& q,std::uint8_t bits) {
    W w{}; const int states=1<<bits;
    for(std::size_t i=0;i<kOruElements;++i)
        w[i]=std::exp(std::complex<double>(0,2*pi*double(q[i])/states))/std::sqrt(double(kOruElements));
    return w;
}
std::array<std::uint8_t,kOruElements> project(const W& w,std::uint8_t bits) {
    std::array<std::uint8_t,kOruElements> q{};
    for(std::size_t i=0;i<kOruElements;++i)q[i]=quantize_phase(std::arg(w[i]),bits);
    return q;
}
std::vector<std::complex<double>> solve(std::vector<std::vector<std::complex<double>>> A,
                                        std::vector<std::complex<double>> b) {
    const std::size_t n=b.size();
    for(std::size_t i=0;i<n;++i) {
        std::size_t pivot=i;
        for(std::size_t r=i+1;r<n;++r) if(std::abs(A[r][i])>std::abs(A[pivot][i])) pivot=r;
        if(std::abs(A[pivot][i])<1e-14) throw std::runtime_error("singular regularized Gram matrix");
        if(pivot!=i){std::swap(A[pivot],A[i]);std::swap(b[pivot],b[i]);}
        const auto d=A[i][i]; for(std::size_t c=i;c<n;++c)A[i][c]/=d; b[i]/=d;
        for(std::size_t r=0;r<n;++r) if(r!=i) {
            const auto f=A[r][i]; if(std::abs(f)==0)continue;
            for(std::size_t c=i;c<n;++c) A[r][c]-=f*A[i][c];
            b[r]-=f*b[i];
        }
    }
    return b;
}
W suppress(const W& d,const std::vector<W>& am,double alpha,double rho) {
    const std::size_t m=am.size(); if(m==0||alpha<=0)return d;
    std::vector<std::vector<std::complex<double>>> G(m,std::vector<std::complex<double>>(m));
    std::vector<std::complex<double>> rhs(m);
    for(std::size_t i=0;i<m;++i){
        rhs[i]=dot_h(am[i],d);
        for(std::size_t j=0;j<m;++j)G[i][j]=dot_h(am[i],am[j]);
        G[i][i]+=rho;
    }
    const auto y=solve(G,rhs); W out=d;
    for(std::size_t n=0;n<kOruElements;++n){
        std::complex<double> correction{};
        for(std::size_t i=0;i<m;++i)correction+=am[i][n]*y[i];
        out[n]-=alpha*correction;
    }
    return out;
}
double objective(const W& w,const W& wb,const W& aL,const std::vector<W>& am,
                 double ccb,double cl,double alpha) {
    double v=ccb*std::norm(dot_h(wb,w))+cl*std::norm(dot_h(aL,w));
    double penalty{}; for(const auto& a:am) penalty+=std::norm(dot_h(a,w));
    if(!am.empty()) penalty/=double(am.size());
    return v-alpha*penalty;
}
W refine(W w,const W& wb,const W& aL,const std::vector<W>& am,
         double ccb,double cl,double alpha,std::uint8_t bits,int sweeps) {
    auto q=project(w,bits); w=from_phases(q,bits); const int states=1<<bits;
    double current=objective(w,wb,aL,am,ccb,cl,alpha);
    for(int sweep=0;sweep<sweeps;++sweep){
        bool changed=false;
        for(std::size_t i=0;i<kOruElements;++i){
            auto best=q[i]; double bestv=current;
            for(int s=0;s<states;++s){
                if(s==q[i])continue;
                auto qt=q; qt[i]=static_cast<std::uint8_t>(s); auto wt=from_phases(qt,bits);
                const double val=objective(wt,wb,aL,am,ccb,cl,alpha);
                if(val>bestv+1e-12){bestv=val;best=static_cast<std::uint8_t>(s);}
            }
            if(best!=q[i]){q[i]=best;w=from_phases(q,bits);current=bestv;changed=true;}
        }
        if(!changed)break;
    }
    return w;
}
double db_gain(const W& a,const W& w,double eps) {
    return 10*std::log10(std::max(std::norm(dot_h(a,w)),eps));
}
double db_loss_corr(const W& ref,const W& w,double eps) {
    return -10*std::log10(std::max(std::norm(dot_h(ref,w)),eps));
}
std::array<std::uint8_t,kRisElements> phase_correct(
    const std::array<std::uint8_t,kRisElements>& base,double delta,std::uint8_t bits) {
    std::array<std::uint8_t,kRisElements> out{}; const int states=1<<bits;
    const int dq=int(std::llround(delta/(2*pi)*states));
    for(std::size_t i=0;i<kRisElements;++i){
        int v=(int(base[i])+dq)%states; if(v<0)v+=states; out[i]=static_cast<std::uint8_t>(v);
    }
    return out;
}
double normalized_common_phase_change(double delta) {
    return std::abs(std::arg(std::exp(std::complex<double>(0,delta))))/pi;
}
}

PerRisDefenseConfig load_per_ris_config(const std::string& path) {
    PerRisDefenseConfig c; if(path.empty())return c;
    std::ifstream in(path); if(!in)throw std::runtime_error("cannot open per-RIS config: "+path);
    c.untrusted_ris.clear(); std::string line;
    while(std::getline(in,line)){
        line=trim(line); if(line.empty()||line[0]=='#')continue;
        const auto p=line.find('='); if(p==std::string::npos)continue;
        const auto key=trim(line.substr(0,p)),value=trim(line.substr(p+1));
        if(key=="fc_hz")c.fc_hz=std::stod(value);
        else if(key=="oru")c.oru=parse_vec3(value);
        else if(key=="authorized_ris")c.authorized_ris=parse_vec3(value);
        else if(key=="untrusted_ris")c.untrusted_ris.push_back(parse_vec3(value));
        else if(key=="strategy_count" || key=="strategies")c.strategy_count=std::stoul(value);
        else if(key=="minimum_anchor_weight")c.minimum_anchor_weight=std::stod(value);
        else if(key=="maximum_authorized_ris_weight")c.maximum_authorized_ris_weight=std::stod(value);
        else if(key=="minimum_null_strength")c.minimum_null_strength=std::stod(value);
        else if(key=="maximum_null_strength")c.maximum_null_strength=std::stod(value);
        else if(key=="shortlist_size")c.shortlist_size=std::stoul(value);
        else if(key=="selection_repetitions")c.selection_repetitions=std::stoi(value);
        else if(key=="validation_repetitions")c.validation_repetitions=std::stoi(value);
        else if(key=="maximum_refinement_sweeps")c.maximum_refinement_sweeps=std::stoi(value);
        else if(key=="reoptimization_period_reports")c.reoptimization_period_reports=std::stoi(value);
        else if(key=="attack_start_sequence")c.attack_start_sequence=std::stoul(value);
        else if(key=="attack_stop_sequence")c.attack_stop_sequence=std::stoul(value);
        else if(key=="initial_serving_beam")c.initial_serving_beam=static_cast<std::uint16_t>(std::stoul(value));
        else if(key=="rho")c.rho=std::stod(value);
        else if(key=="maximum_serving_loss_db")c.maximum_serving_loss_db=std::stod(value);
        else if(key=="maximum_authorized_ris_loss_db")c.maximum_authorized_ris_loss_db=std::stod(value);
        else if(key=="maximum_untrusted_gain_db")c.maximum_untrusted_gain_db=std::stod(value);
        else if(key=="minimum_per_ris_reduction_db")c.minimum_per_ris_reduction_db=std::stod(value);
        else if(key=="minimum_validated_improvement_db")c.minimum_validated_improvement_db=std::stod(value);
        else if(key=="lambda_l")c.lambda_l=std::stod(value);
        else if(key=="lambda_m")c.lambda_m=std::stod(value);
        else if(key=="lambda_c")c.lambda_c=std::stod(value);
    }
    if(c.untrusted_ris.empty()) throw std::runtime_error("per-RIS config contains no untrusted_ris entries");
    return c;
}

DeterministicPerRisDefense::DeterministicPerRisDefense(PerRisDefenseConfig cfg):cfg_(std::move(cfg)){
    build_geometry(); build_candidates();
    if(cfg_.initial_serving_beam>=codebook_.size())cfg_.initial_serving_beam=0;
    serving_.weights=codebook_[cfg_.initial_serving_beam];
    serving_.oru_phase_index=project(serving_.weights,cfg_.oru_phase_bits);
    serving_.weights=from_phases(serving_.oru_phase_index,cfg_.oru_phase_bits);
    serving_.ris_phase_index.fill(0); serving_.source_beam=cfg_.initial_serving_beam;
    serving_.strategy_index=-1; serving_.reason="initial-serving-command";
    nominal_serving_=serving_;
    nominal_serving_.reason="nominal-S1-serving-command";
}

void DeterministicPerRisDefense::set_nominal_serving_command(
    const std::array<std::uint8_t,kOruElements>& oru_phase_index,
    const std::array<std::uint8_t,kRisElements>& ris_phase_index,
    std::uint16_t source_beam) {
    PerRisCommand command{};
    command.oru_phase_index = oru_phase_index;
    command.ris_phase_index = ris_phase_index;
    command.weights = from_phases(command.oru_phase_index,cfg_.oru_phase_bits);
    command.source_beam = source_beam < codebook_.size() ? source_beam : cfg_.initial_serving_beam;
    command.strategy_index = -1;
    command.projected = false;
    command.reason = "externally synchronized nominal S1 command";
    nominal_serving_ = command;
    serving_ = command;
    reset_cycle();
    state_ = State::Idle;
}

void DeterministicPerRisDefense::build_geometry(){
    const double wavelength=cfg_.propagation_speed/cfg_.fc_hz;
    const auto [azL,elL]=azel(cfg_.oru,cfg_.authorized_ris);
    // MATLAB uses phased.SteeringVector with NumPhaseShifterBits=5 for the
    // O-RU steering object. Quantize the geometry steering vectors to the
    // same O-RU phase alphabet before candidate synthesis.
    a_l_=from_phases(project(steering(cfg_.oru_rows,cfg_.oru_columns,wavelength,azL,elL),
                                  cfg_.oru_phase_bits),cfg_.oru_phase_bits);
    a_m_.clear();
    for(const auto& p:cfg_.untrusted_ris){
        const auto [az,el]=azel(cfg_.oru,p);
        a_m_.push_back(from_phases(project(
            steering(cfg_.oru_rows,cfg_.oru_columns,wavelength,az,el),
            cfg_.oru_phase_bits),cfg_.oru_phase_bits));
    }
    codebook_.clear();
    for(std::size_t b=0;b<cfg_.num_beams;++b){
        const double azdeg=-60.0+120.0*double(b)/double(cfg_.num_beams-1);
        codebook_.push_back(from_phases(project(
            steering(cfg_.oru_rows,cfg_.oru_columns,wavelength,azdeg*pi/180.0,elL),
            cfg_.oru_phase_bits),cfg_.oru_phase_bits));
    }
}

void DeterministicPerRisDefense::build_candidates(){
    candidates_.clear();
    for(std::size_t b=0;b<codebook_.size();++b){
        auto aligned=a_l_; const double phase=-std::arg(dot_h(codebook_[b],a_l_));
        for(auto& x:aligned)x*=std::exp(std::complex<double>(0,phase));
        for(std::size_t k=0;k<cfg_.strategy_count;++k){
            const double u=cfg_.strategy_count<=1?0.0:double(k)/double(cfg_.strategy_count-1);

            // Exact MATLAB S7-D deterministic strategy lattice:
            // anchorLevels      = linspace(1,minAnchor,N)
            // authorizedLevels  = linspace(0,maxAuthorized,N), then reversed
            // nullLevels        = linspace(minNull,maxNull,N)
            const double ccb=1.0-u*(1.0-cfg_.minimum_anchor_weight);
            const double cl=cfg_.maximum_authorized_ris_weight*(1.0-u);
            const double alpha=cfg_.minimum_null_strength+
                u*(cfg_.maximum_null_strength-cfg_.minimum_null_strength);

            W d{}; for(std::size_t i=0;i<kOruElements;++i)d[i]=ccb*codebook_[b][i]+cl*aligned[i];
            if(norm2(d)<=cfg_.epsilon)continue;
            auto raw=suppress(d,a_m_,alpha,cfg_.rho); if(norm2(raw)<=cfg_.epsilon)continue;
            auto qp=project(raw,cfg_.oru_phase_bits); auto wp=from_phases(qp,cfg_.oru_phase_bits);
            auto wo=refine(wp,codebook_[b],a_l_,a_m_,ccb,cl,alpha,cfg_.oru_phase_bits,cfg_.maximum_refinement_sweeps);

            auto add_unique=[&](Candidate candidate){
                for(const auto& oldCandidate:candidates_){
                    if(std::abs(dot_h(candidate.weights,oldCandidate.weights))>1.0-1e-12) return;
                }
                candidates_.push_back(std::move(candidate));
            };

            Candidate cp{}; cp.beam=static_cast<std::uint16_t>(b);cp.strategy=int(k);cp.projected=true;cp.weights=wp;cp.phases=qp;add_unique(cp);
            Candidate co=cp;co.projected=false;co.weights=wo;co.phases=project(wo,cfg_.oru_phase_bits);add_unique(co);
        }
    }
}

std::vector<DeterministicPerRisDefense::Candidate> DeterministicPerRisDefense::feasible_shortlist() {
    std::vector<Candidate> feasible;
    for(auto q:candidates_){
        q.serving_loss_db=db_loss_corr(serving_.weights,q.weights,cfg_.epsilon);
        const double candidate_l=db_gain(a_l_,q.weights,cfg_.epsilon),serving_l=db_gain(a_l_,serving_.weights,cfg_.epsilon);
        q.authorized_loss_db=serving_l-candidate_l;
        bool all=true; double worst=std::numeric_limits<double>::infinity();
        q.serving_untrusted_gain_db.clear();
        q.candidate_untrusted_gain_db.clear();
        q.reduction_db.clear();
        q.margin_db.clear();
        for(const auto& a:a_m_){
            const double gs=db_gain(a,serving_.weights,cfg_.epsilon),gq=db_gain(a,q.weights,cfg_.epsilon),dg=gs-gq;
            const double margin=std::max(cfg_.maximum_untrusted_gain_db-gq,dg-cfg_.minimum_per_ris_reduction_db);
            q.serving_untrusted_gain_db.push_back(gs);
            q.candidate_untrusted_gain_db.push_back(gq);
            q.reduction_db.push_back(dg);
            q.margin_db.push_back(margin);
            worst=std::min(worst,margin); if(margin<0)all=false;
        }
        q.worst_margin_db=worst;
        if(q.serving_loss_db>cfg_.maximum_serving_loss_db||q.authorized_loss_db>cfg_.maximum_authorized_ris_loss_db||!all)continue;
        const double delta=std::arg(dot_h(a_l_,serving_.weights))-std::arg(dot_h(a_l_,q.weights));
        q.ris_phases=phase_correct(serving_.ris_phase_index,delta,cfg_.ris_phase_bits);

        // Match the MATLAB geometric command-change cost:
        // 0.5 * I{candidate seed beam != serving beam}
        // + 0.5 * |wrapped common authorized-RIS phase correction| / pi.
        const double beam_switch=(q.beam!=serving_.source_beam)?1.0:0.0;
        const double cost=0.5*beam_switch+0.5*normalized_common_phase_change(delta);
        q.score=-q.serving_loss_db-cfg_.lambda_l*std::max(0.0,q.authorized_loss_db)+cfg_.lambda_m*q.worst_margin_db-cfg_.lambda_c*cost;
        feasible.push_back(q);
    }
    std::sort(feasible.begin(),feasible.end(),[](const Candidate&a,const Candidate&b){return a.score>b.score;});
    last_feasible_count_=feasible.size();
    if(feasible.size()>cfg_.shortlist_size)feasible.resize(cfg_.shortlist_size);
    return feasible;
}

PerRisCommand DeterministicPerRisDefense::candidate_command(const Candidate& q) const {
    PerRisCommand c{};c.weights=q.weights;c.oru_phase_index=q.phases;c.ris_phase_index=q.ris_phases;c.source_beam=q.beam;c.strategy_index=q.strategy;c.projected=q.projected;c.reason=q.projected?"projected-candidate":"refined-candidate";return c;
}
PerRisCandidateMetrics DeterministicPerRisDefense::metrics_of(const Candidate& q) const {
    PerRisCandidateMetrics m{};
    m.valid=true; m.beam=q.beam; m.strategy=q.strategy; m.projected=q.projected;
    m.score=q.score; m.serving_loss_db=q.serving_loss_db;
    m.authorized_loss_db=q.authorized_loss_db; m.worst_margin_db=q.worst_margin_db;
    m.serving_untrusted_gain_db=q.serving_untrusted_gain_db;
    m.candidate_untrusted_gain_db=q.candidate_untrusted_gain_db;
    m.reduction_db=q.reduction_db; m.margin_db=q.margin_db;
    return m;
}
void DeterministicPerRisDefense::attach_common(PerRisStepResult& r) const {
    r.feasible_count=last_feasible_count_;
    r.shortlist_count=shortlist_.size();
}
PerRisStepResult DeterministicPerRisDefense::send_candidate(std::size_t i,const std::string& why){
    PerRisStepResult r{};r.send_command=true;r.command=candidate_command(shortlist_.at(i));r.state="PROBE_SELECTION";r.message=why;
    r.candidate_metrics=metrics_of(shortlist_.at(i)); attach_common(r); return r;
}
PerRisStepResult DeterministicPerRisDefense::send_serving(const std::string& why){
    PerRisStepResult r{};r.send_command=true;r.command=serving_;r.state="VALIDATE_SERVING";r.message=why;
    attach_common(r); return r;
}
PerRisStepResult DeterministicPerRisDefense::send_selected(const std::string& why){
    PerRisStepResult r{};r.send_command=true;r.command=candidate_command(selected_);r.state="VALIDATE_CANDIDATE";r.message=why;
    r.candidate_metrics=metrics_of(selected_); attach_common(r); return r;
}
void DeterministicPerRisDefense::reset_cycle(){active_candidate_=0;repetition_count_=0;hold_count_=0;accumulator_=0;selection_means_.clear();validation_serving_mean_=0;}

PerRisStepResult DeterministicPerRisDefense::on_measurement(const KpmReport& kpm){
    const bool active=kpm.sequence>=cfg_.attack_start_sequence&&kpm.sequence<=cfg_.attack_stop_sequence;
    if(!active){
        state_=State::Idle; reset_cycle();
        if(attack_was_active_){
            attack_was_active_=false;
            serving_=nominal_serving_;
            auto r=send_serving("attack window ended; restore nominal S1 serving command");
            r.state="RESTORE_NOMINAL";
            return r;
        }
        if(!bootstrap_sent_){
            bootstrap_sent_=true;
            serving_=nominal_serving_;
            auto r=send_serving("synchronize nominal S1 serving command with mock plant");
            r.state="BOOTSTRAP";
            return r;
        }
        PerRisStepResult r{};r.state="IDLE";r.message="outside configured attack-active sequence";attach_common(r);return r;
    }
    attack_was_active_=true;

    if(state_==State::Idle){
        shortlist_=feasible_shortlist(); reset_cycle();
        if(shortlist_.empty()){PerRisStepResult r{};r.state="FALLBACK";r.message="no geometrically feasible per-RIS candidate";attach_common(r);return r;}
        selection_means_.assign(shortlist_.size(),-std::numeric_limits<double>::infinity()); state_=State::ProbeSelection;
        return send_candidate(0,"start CSI-RS shortlist probing");
    }
    if(state_==State::ProbeSelection){
        accumulator_+=kpm.sinr_db; ++repetition_count_;
        if(repetition_count_<cfg_.selection_repetitions){PerRisStepResult r{};r.state="PROBE_SELECTION";r.message="collecting selection repetitions";r.candidate_metrics=metrics_of(shortlist_.at(active_candidate_));attach_common(r);return r;}
        selection_means_[active_candidate_]=accumulator_/repetition_count_;
        const double completed_mean=selection_means_[active_candidate_];
        accumulator_=0;repetition_count_=0;
        ++active_candidate_;
        if(active_candidate_<shortlist_.size()){
            auto r=send_candidate(active_candidate_,"probe next shortlisted candidate");
            r.selection_mean_db=completed_mean;
            return r;
        }
        const auto it=std::max_element(selection_means_.begin(),selection_means_.end());
        selected_=shortlist_[std::distance(selection_means_.begin(),it)]; state_=State::ValidateServing;
        auto r=send_serving("validate current serving command on separate repetitions");
        r.candidate_metrics=metrics_of(selected_);
        r.selection_mean_db=*it;
        return r;
    }
    if(state_==State::ValidateServing){
        accumulator_+=kpm.sinr_db;++repetition_count_;
        if(repetition_count_<cfg_.validation_repetitions){PerRisStepResult r{};r.state="VALIDATE_SERVING";r.message="collecting serving validation repetitions";r.candidate_metrics=metrics_of(selected_);attach_common(r);return r;}
        validation_serving_mean_=accumulator_/repetition_count_;accumulator_=0;repetition_count_=0;state_=State::ValidateCandidate;
        auto r=send_selected("validate selected defensive candidate");
        r.validation_serving_mean_db=validation_serving_mean_;
        return r;
    }
    if(state_==State::ValidateCandidate){
        accumulator_+=kpm.sinr_db;++repetition_count_;
        if(repetition_count_<cfg_.validation_repetitions){PerRisStepResult r{};r.state="VALIDATE_CANDIDATE";r.message="collecting candidate validation repetitions";r.candidate_metrics=metrics_of(selected_);r.validation_serving_mean_db=validation_serving_mean_;attach_common(r);return r;}
        const double candidate_mean=accumulator_/repetition_count_,improvement=candidate_mean-validation_serving_mean_;
        accumulator_=0;repetition_count_=0;state_=State::Hold;hold_count_=0;
        const bool per_ris_valid=std::all_of(
            selected_.margin_db.begin(),selected_.margin_db.end(),
            [](double margin_db){
                return std::isfinite(margin_db)&&margin_db>=0.0;
            });

        if(improvement>=cfg_.minimum_validated_improvement_db&&per_ris_valid){
            // The defensive command is deployed to the plant, but it must not
            // replace the current non-defensive serving reference. Validation
            // and fallback remain anchored to C_serv(t).
            auto deployed=candidate_command(selected_);
            deployed.reason="validated-deterministic-command";

            PerRisStepResult r{};
            r.send_command=true;
            r.accepted=true;
            r.command=deployed;
            r.state="DEPLOY";
            r.candidate_metrics=metrics_of(selected_);
            r.validation_serving_mean_db=validation_serving_mean_;
            r.validation_candidate_mean_db=candidate_mean;
            r.validated_improvement_db=improvement;
            attach_common(r);

            std::ostringstream os;
            os<<std::fixed<<std::setprecision(3)
              <<"validated SINR improvement="<<improvement
              <<" dB, per_ris_valid=1";
            r.message=os.str();
            return r;
        }

        std::ostringstream fail;
        fail<<std::fixed<<std::setprecision(3)
            <<"validation failed; restore serving command; improvement="
            <<improvement<<" dB, per_ris_valid="<<(per_ris_valid?1:0);

        auto r=send_serving(fail.str());
        r.state="FALLBACK";
        r.candidate_metrics=metrics_of(selected_);
        r.validation_serving_mean_db=validation_serving_mean_;
        r.validation_candidate_mean_db=candidate_mean;
        r.validated_improvement_db=improvement;
        return r;
    }
    if(state_==State::Hold){
        ++hold_count_;PerRisStepResult r{};r.state="HOLD";r.message="holding validated/fallback serving command";attach_common(r);
        if(selected_.strategy>=0)r.candidate_metrics=metrics_of(selected_);
        if(hold_count_>=cfg_.reoptimization_period_reports){state_=State::Idle;reset_cycle();}
        return r;
    }
    return {};
}

}  // namespace oranris
