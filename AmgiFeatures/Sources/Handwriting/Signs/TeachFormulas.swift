//
//  TeachFormulas.swift
//  Handwriting
//

/// Formulas to copy. Together they have the letters and signs that lectures
/// use most, each one several times.
package enum TeachFormulas {
    package static let all = [
        #"J(\theta)=\mathbb{E}_{\tau\sim p_\theta}[R(\tau)]"#, #"p(x)=\frac{1}{\sqrt{2\pi\sigma^2}}e^{-\frac{(x-\mu)^2}{2\sigma^2}}"#,
        #"\nabla_\theta J=\int p_\theta(\tau)\nabla_\theta\log p_\theta(\tau)R(\tau)d\tau"#, #"\theta_{k+1}=\theta_k+\alpha\nabla_\theta J(\theta_k)"#,
        #"V^\pi(s)=\sum_a\pi(a|s)Q^\pi(s,a)"#, #"Q(s,a)=r+\gamma\max_{a^\prime}Q(s^\prime,a^\prime)"#, #"A(s,a)=Q(s,a)-V(s)"#,
        #"\delta_t=r_t+\gamma V(s_{t+1})-V(s_t)"#, #"M(q)\ddot{q}+C(q,\dot{q})\dot{q}+g(q)=\tau"#, #"\dot{x}=J(q)\dot{q}"#,
        #"u=-K(x-x_d)-D\dot{x}"#, #"p(x|z)=\frac{p(z|x)p(x)}{p(z)}"#, #"w^*=(X^TX+\lambda I)^{-1}X^Ty"#, #"L=-\sum_{i=1}^{n}y_i\log\hat{y}_i"#,
        #"\sigma(z)=\frac{1}{1+e^{-z}}"#, #"D_{KL}(p\|q)=\int p(x)\log\frac{p(x)}{q(x)}dx"#, #"x_{t+1}=Ax_t+Bu_t+w_t"#, #"K=PH^T(HPH^T+R)^{-1}"#,
        #"\ddot{y}=\alpha(\beta(g-y)-\dot{y})+f(x)"#, #"\psi_i(x)=\exp(-h_i(x-c_i)^2)"#, #"\sum_{n=0}^{\infty}\frac{1}{n!}=e"#, #"\int_a^bf(x)dx=F(b)-F(a)"#,
        #"\lim_{h\to0}\frac{f(x+h)-f(x)}{h}"#, #"\frac{\partial f}{\partial x_j}=0"#, #"a^2+b^2=c^2"#, #"x=\frac{-b\pm\sqrt{b^2-4ac}}{2a}"#,
        #"\|x\|_2\leq\varepsilon"#, #"\forall x\in\mathbb{R}^n"#, #"A\subseteq B\cup C"#, #"\phi(x)^T\phi(y)=k(x,y)"#, #"f\sim GP(m,k)"#,
        #"\hat{A}_t=\sum_{l=0}^{\infty}(\gamma\lambda)^l\delta_{t+l}"#, #"\min_x x^TQx\quad Ax\leq b"#, #"\rho=\frac{\pi_\theta(a|s)}{\pi_\beta(a|s)}"#,
        #"H(\pi)=-\sum_a\pi(a)\log\pi(a)"#, #"\eta\cdot\Sigma^{-1}(x-\mu)"#, #"R_{t+1}\approx\omega\times\Delta t"#, #"y=Wx+b"#, #"z=5u-3v+7w"#, #"846.2+13.9\neq957"#,
    ]
}
